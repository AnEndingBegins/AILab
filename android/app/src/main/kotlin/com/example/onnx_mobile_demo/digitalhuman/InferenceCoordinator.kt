package com.example.onnx_mobile_demo.digitalhuman

import android.content.Context
import android.content.ComponentCallbacks2
import android.os.Handler
import android.os.Looper
import com.openmoss.ttsnano.onnxruntime.MossOnnxDemoEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.BufferedOutputStream
import java.io.FileOutputStream
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.CancellationException
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicLong

/** Main thread accepts commands; one process-wide worker owns every model and audio resource. */
class InferenceCoordinator(private val context: Context, private val emit: (Map<String, Any>) -> Unit) {
    companion object {
        private val worker = Executors.newSingleThreadExecutor { task -> Thread(task, "ailab-inference").apply { isDaemon = true } }
    }
    private val main = Handler(Looper.getMainLooper())
    val root = File(context.filesDir, "models")
    private val cache = context.cacheDir
    private val inventory = ModelInventory(root)
    private val audio = OfflineAudio()
    private val epoch = AtomicLong(0)
    @Volatile private var session: String? = null
    private var ready = false // main thread only
    private var busy = false // main thread only
    private val history = ArrayList<String>() // worker only
    // TTS sessions stay warm while the chat page is active. Worker thread owns this field.
    private var ttsEngine: MossOnnxDemoEngine? = null
    @Volatile private var ttsOwner: String? = null
    @Volatile private var ttsGeneration = 0L

    fun capabilities() = inventory.capabilities()
    /** Debug-only fixed input makes device timing comparisons independent of LLM output. */
    fun benchmarkSpeech(result: MethodChannel.Result, text: String, voice: String) {
        if (text.isBlank() || text.length > 160) { result.error("INPUT", "Expected 1-160 characters", null); return }
        if (busy) { result.error("BUSY", "Inference is running", null); return }
        busy = true
        val generation = epoch.get()
        worker.execute {
            try {
                val started = System.nanoTime()
                val tokenizer = File(root, "moss/MOSS-TTS-Nano-100M-ONNX/tokenizer.model").absolutePath.toByteArray(Charsets.UTF_8)
                val tokens = NativeModels.tokenize(tokenizer, text.toByteArray(Charsets.UTF_8))
                var loaded = 0L
                val output = MossOnnxDemoEngine(File(root, "moss"), cache, 4) { epoch.get() != generation }.use { tts ->
                    loaded = (System.nanoTime() - started) / 1_000_000
                    tts.synthesize(tokens, outputFile = File(root.parentFile, "speech-probe.wav"), voice = voice, maxFrames = (text.length * 4).coerceIn(24, 160), verifyFullCodec = true)
                }
                // Diagnostic round-trip catches extra recognized words after a known phrase.
                val asr = NativeAsr.create(File(root, "x_asr").absolutePath.toByteArray(Charsets.UTF_8))
                check(asr != 0L) { "Probe ASR initialization failed" }
                val transcript = try {
                    val pcm = FloatArray(output.pcm.size / 3) { i ->
                        (output.pcm[i * 3] + output.pcm[i * 3 + 1] + output.pcm[i * 3 + 2]) / 3
                    }
                    for (offset in pcm.indices step 1600) {
                        if (epoch.get() != generation) throw CancellationException()
                        NativeAsr.accept(asr, pcm.copyOfRange(offset, minOf(offset + 1600, pcm.size)), false)
                    }
                    NativeAsr.accept(asr, FloatArray(4800), true).toString(Charsets.UTF_8)
                } finally { NativeAsr.release(asr) }
                main.post { busy = false; result.success(mapOf("loadMs" to loaded, "firstPcmMs" to output.firstPcmMs, "synthesisMs" to output.elapsedMs, "audioMs" to output.durationMs, "frames" to output.generatedFrames, "transcript" to transcript)) }
            } catch (error: Exception) { main.post { busy = false; result.error("PROBE", error.message, null) } }
        }
    }
    private fun valid(owner: String, generation: Long) = session == owner && epoch.get() == generation
    private fun event(owner: String, generation: Long, type: String, vararg values: Pair<String, Any>) {
        main.post { if (valid(owner, generation)) emit(mapOf("session" to owner, "request" to generation, "type" to type) + values) }
    }
    fun initialize(owner: String, result: MethodChannel.Result) {
        cancel()
        session = owner; ready = false; busy = true
        val generation = epoch.get()
        worker.execute {
            try {
                NativeModels.release(); history.clear()
                PackagedModelInstaller(context, root).installIfNeeded { !valid(owner, generation) }
                inventory.verify { !valid(owner, generation) }
                val caps = capabilities()
                check(caps["llm"] == true) { "Pocket model files are missing: ${root.absolutePath}" }
                main.post {
                    if (valid(owner, generation)) { ready = true; busy = false; result.success(caps) }
                    else result.error("CANCELLED", "Initialization cancelled", null)
                }
            } catch (error: Exception) {
                main.post {
                    if (valid(owner, generation)) { ready = false; busy = false }
                    result.error("MODEL_INIT", error.message, null)
                }
            }
        }
    }
    private fun launch(owner: String, result: MethodChannel.Result, block: (Long) -> Unit) {
        if (session != owner || !ready) { result.error("NOT_READY", "Initialize this page first", null); return }
        if (busy) { result.error("BUSY", "Wait for the previous operation to finish", null); return }
        busy = true
        val generation = epoch.incrementAndGet()
        NativeModels.prepare()
        result.success(generation)
        worker.execute {
            try {
                if (valid(owner, generation)) block(generation)
            } catch (_: CancellationException) {
            } catch (error: Exception) {
                event(owner, generation, "error", "message" to (error.message ?: error.javaClass.simpleName))
            } finally {
                NativeModels.release()
                AvatarSignal.mouth = 0f
                main.post {
                    if (valid(owner, generation)) {
                        busy = false
                        emit(mapOf("session" to owner, "request" to generation, "type" to "idle"))
                    }
                }
            }
        }
    }
    fun generate(owner: String, prompt: String, speech: Boolean, result: MethodChannel.Result) {
        if (prompt.isBlank() || prompt.length > 1024) { result.error("INPUT", "Input must contain 1-1024 characters", null); return }
        launch(owner, result) { generation ->
            event(owner, generation, "state", "message" to "正在加载 Pocket")
            NativeModels.load(File(root, "pocket").absolutePath.toByteArray(Charsets.UTF_8))
            if (!valid(owner, generation)) throw CancellationException()
            var answer = ""
            var lastEmit = 0L
            val llmStarted = System.nanoTime()
            NativeModels.generate(prompt.toByteArray(Charsets.UTF_8), history.map { it.toByteArray(Charsets.UTF_8) }.toTypedArray(), object : TextCallback {
                override fun onText(text: ByteArray) {
                    answer = text.toString(Charsets.UTF_8)
                    val now = System.nanoTime()
                    if (now - lastEmit > 50_000_000L && !answer.endsWith('\uFFFD')) {
                        lastEmit = now; event(owner, generation, "partial", "text" to answer)
                    }
                }
            })
            android.util.Log.i("AILabSpeech", "pocketGenerationMs=${(System.nanoTime() - llmStarted) / 1_000_000}")
            // Release LLM allocations before creating the four TTS sessions.
            NativeModels.release()
            if (!valid(owner, generation)) throw CancellationException()
            check(answer.isNotBlank()) { "Pocket returned an empty response" }
            history.add(prompt); history.add(answer)
            while (history.size > 6) { history.removeAt(0); history.removeAt(0) }
            event(owner, generation, "reply", "text" to answer)
            if (speech && inventory.capabilities()["tts"] == true) speak(owner, generation, answer)
        }
    }
    fun startAsr(owner: String, result: MethodChannel.Result) {
        if (!busy) audio.finishRecording = false
        launch(owner, result) { generation ->
        check(inventory.capabilities()["asr"] == true) { "X-ASR models missing" }
        event(owner, generation, "state", "message" to "正在聆听")
        val text = audio.recognize(File(root, "x_asr"), { !valid(owner, generation) }) {
            event(owner, generation, "asrPartial", "text" to it)
        }
        if (valid(owner, generation)) event(owner, generation, "asrFinal", "text" to text)
        }
    }
    fun stopAsr() { audio.finishRecording = true }
    private fun speak(owner: String, generation: Long, text: String) {
        event(owner, generation, "state", "message" to "正在合成语音")
        val started = System.nanoTime()
        android.util.Log.i("AILabSpeech", "ttsStart chars=${text.codePointCount(0, text.length)} segments=${SpeechText.sentences(text).size}")
        ttsOwner = owner
        ttsGeneration = generation
        val loadStarted = System.nanoTime()
        val tts = ttsEngine ?: MossOnnxDemoEngine(File(root, "moss"), cache, 4) {
            val activeOwner = ttsOwner
            activeOwner == null || !valid(activeOwner, ttsGeneration)
        }.also { ttsEngine = it }
        if ((System.nanoTime() - loadStarted) / 1_000_000 > 100) {
            android.util.Log.i("AILabSpeech", "ttsSessionsLoadedMs=${(System.nanoTime() - loadStarted) / 1_000_000}")
        } else {
            android.util.Log.i("AILabSpeech", "ttsSessionsReused=true")
        }
        try {
            val tokenizer = File(root, "moss/MOSS-TTS-Nano-100M-ONNX/tokenizer.model").absolutePath.toByteArray(Charsets.UTF_8)
            val spool = File(cache, "speech-$generation.pcm")
            var totalSamples = 0L
            val maxSamples = 60L * 48_000
            var first = true
            try {
                BufferedOutputStream(FileOutputStream(spool), 256 * 1024).use { outputStream ->
                    for (segment in SpeechText.sentences(text)) {
                        if (!valid(owner, generation)) throw CancellationException()
                        val tokens = NativeModels.tokenize(tokenizer, segment.toByteArray(Charsets.UTF_8))
                        val maxFrames = (segment.codePointCount(0, segment.length) * 4).coerceIn(24, 160)
                        val output = tts.synthesize(tokens, maxFrames = maxFrames, onPcm = { pcm, rate ->
                            check(rate == 48_000) { "Unexpected codec rate: $rate" }
                            check(totalSamples + pcm.size <= maxSamples) { "Speech exceeded the 60 second playback limit" }
                            val bytes = ByteBuffer.allocate(pcm.size * 4).order(ByteOrder.LITTLE_ENDIAN)
                            pcm.forEach(bytes::putFloat)
                            outputStream.write(bytes.array())
                            totalSamples += pcm.size
                            if (first) {
                                first = false
                                android.util.Log.i("AILabSpeech", "firstPCM=${(System.nanoTime() - started) / 1_000_000}ms")
                            }
                        })
                        android.util.Log.i("AILabSpeech", "synthesis=${output.elapsedMs}ms audio=${output.durationMs}ms frames=${output.generatedFrames}")
                    }
                }
                check(totalSamples > 0) { "TTS generated no audio" }
                val durationMs = totalSamples * 1000L / 48_000
                android.util.Log.i("AILabSpeech", "renderedAudioMs=$durationMs synthesisToPlayMs=${(System.nanoTime() - started) / 1_000_000}")
                audio.playPcmFile(48_000, spool, durationMs, { !valid(owner, generation) }, { amplitude ->
                    event(owner, generation, "mouth", "value" to amplitude.toDouble())
                }, onPlaybackStarted = {
                    android.util.Log.i("AILabSpeech", "audioPlaybackStartedMs=${(System.nanoTime() - started) / 1_000_000}")
                    event(owner, generation, "state", "message" to "正在播放 · ${((durationMs + 999) / 1000)} 秒")
                }, onRemaining = { remaining ->
                    event(owner, generation, "state", "message" to "正在播放 · 剩余 ${((remaining + 999) / 1000)} 秒")
                })
                android.util.Log.i("AILabSpeech", "playbackFinished=true durationMs=$durationMs")
            } finally {
                spool.delete()
            }
        } finally {
            ttsOwner = null
        }
    }
    /** Cancellation never frees native state concurrently with inference. */
    private fun cancel() {
        epoch.incrementAndGet()
        NativeModels.interrupt()
        audio.stop()
    }
    fun interrupt(owner: String?, result: MethodChannel.Result? = null) {
        if (owner != null && session != owner) { result?.success(null); return }
        val stoppedOwner = session
        val stoppedRequest = epoch.get()
        cancel()
        val generation = epoch.get()
        worker.execute {
            NativeModels.release()
            if (result == null) releaseTts()
            main.post {
                if (epoch.get() == generation) busy = false
                result?.success(null)
                // A caller with a Result handles its own completion. Sending a second idle
                // can reach Flutter after the next microphone request has already started.
                if (result == null && stoppedOwner != null && valid(stoppedOwner, generation)) {
                    emit(mapOf("session" to stoppedOwner, "request" to stoppedRequest, "type" to "idle", "cancelled" to true))
                }
            }
        }
    }
    fun dispose(owner: String?, result: MethodChannel.Result? = null) {
        if (owner != null && session != owner) { result?.success(null); return }
        cancel(); session = null; ready = false
        worker.execute {
            NativeModels.release(); releaseTts(); history.clear()
            main.post { result?.success(null) }
        }
    }
    /** Called only from the serialized inference worker. */
    private fun releaseTts() {
        ttsOwner = null
        runCatching { ttsEngine?.close() }
        ttsEngine = null
    }
    fun trimMemory(level: Int) {
        if (level >= ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW) {
            // Serialized behind current inference so ONNX sessions are never closed in use.
            worker.execute { releaseTts() }
        }
    }
    fun avatarError(message: String) {
        session?.let { event(it, epoch.get(), "avatarError", "message" to message) }
    }
}




