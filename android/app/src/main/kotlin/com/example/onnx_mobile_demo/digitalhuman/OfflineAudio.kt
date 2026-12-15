package com.example.onnx_mobile_demo.digitalhuman

import android.annotation.SuppressLint
import android.media.*
import java.io.File
import java.io.BufferedInputStream
import java.io.FileInputStream
import java.util.concurrent.CancellationException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import kotlin.math.sqrt
import kotlin.math.min

/** Record, recognizer and track have one worker owner; stop() only requests cancellation. */
class OfflineAudio {
    private val lock = Any()
    private var track: AudioTrack? = null
    private var recorder: AudioRecord? = null
    @Volatile var finishRecording = false

    fun stop() {
        synchronized(lock) {
            runCatching { recorder?.stop() }
            runCatching { track?.pause(); track?.flush() }
        }
        AvatarSignal.mouth = 0f
    }

    @SuppressLint("MissingPermission")
    fun recognize(root: File, cancelled: () -> Boolean, partial: (String) -> Unit): String {
        val recognizer = NativeAsr.create(root.absolutePath.toByteArray(Charsets.UTF_8))
        check(recognizer != 0L) { "X-ASR initialization failed" }
        var input: AudioRecord? = null
        try {
            if (cancelled()) return ""
            val size = AudioRecord.getMinBufferSize(16000, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
            require(size > 0) { "Microphone configuration unavailable" }
            input = AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, 16000, AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT, maxOf(size, 6400))
            check(input.state == AudioRecord.STATE_INITIALIZED) { "Microphone initialization failed" }
            synchronized(lock) {
                if (cancelled()) return ""
                recorder = input
                input.startRecording()
            }
            val buffer = ShortArray(1600)
            val started = System.nanoTime()
            var previous = ""
            while (!cancelled() && !finishRecording && System.nanoTime() - started < 30_000_000_000L) {
                val count = input.read(buffer, 0, buffer.size)
                if (count <= 0) { if (cancelled()) return ""; error("Microphone read failed: $count") }
                val text = NativeAsr.accept(recognizer, FloatArray(count) { buffer[it] / 32768f }, false).toString(Charsets.UTF_8).trim()
                if (text != previous) { partial(text); previous = text }
                if (text.isNotBlank() && NativeAsr.endpoint(recognizer)) break
            }
            if (cancelled()) return ""
            return NativeAsr.accept(recognizer, FloatArray(0), true).toString(Charsets.UTF_8).trim()
        } finally {
            synchronized(lock) {
                recorder = null
                runCatching { input?.stop() }; input?.release()
            }
            NativeAsr.release(recognizer)
        }
    }

    /** Playback starts only after synthesis has completed, so the decoder cannot underrun it. */
    fun playPcmFile(sampleRate: Int, file: File, durationMs: Long, cancelled: () -> Boolean,
                    level: (Float) -> Unit, onPlaybackStarted: () -> Unit,
                    onRemaining: (Long) -> Unit) {
        BufferedInputStream(FileInputStream(file), 64 * 1024).use { input ->
            val chunkSamples = sampleRate / 10
            val bytes = ByteArray(chunkSamples * 4)
            playChunks(sampleRate, cancelled, level, durationMs, onPlaybackStarted, onRemaining) { tick ->
                if (cancelled()) throw CancellationException()
                var count = 0
                while (count < bytes.size) {
                    tick()
                    val read = input.read(bytes, count, bytes.size - count)
                    if (read < 0) break
                    count += read
                }
                if (count == 0) null else {
                    check(count % 4 == 0) { "Corrupt PCM spool length" }
                    val buffer = ByteBuffer.wrap(bytes, 0, count).order(ByteOrder.LITTLE_ENDIAN)
                    FloatArray(count / 4) { buffer.float }
                }
            }
        }
    }

    private fun playChunks(sampleRate: Int, cancelled: () -> Boolean, level: (Float) -> Unit,
                           durationMs: Long, onPlaybackStarted: () -> Unit,
                           onRemaining: (Long) -> Unit, next: (() -> Unit) -> FloatArray?) {
        val size = AudioTrack.getMinBufferSize(sampleRate, AudioFormat.CHANNEL_OUT_MONO, AudioFormat.ENCODING_PCM_FLOAT)
        require(size > 0) { "Unsupported speech sample rate: $sampleRate" }
        val output = AudioTrack.Builder()
            .setAudioAttributes(AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA).setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build())
            .setAudioFormat(AudioFormat.Builder().setSampleRate(sampleRate).setChannelMask(AudioFormat.CHANNEL_OUT_MONO).setEncoding(AudioFormat.ENCODING_PCM_FLOAT).build())
            .setBufferSizeInBytes(maxOf(size, sampleRate / 10 * 4))
            .setTransferMode(AudioTrack.MODE_STREAM).build()
        try {
            synchronized(lock) { if (cancelled()) return; track = output }
            val chunk = maxOf(1, sampleRate / 50)
            var writtenTotal = 0
            var smoothed = 0f
            data class Pending(val start: Int, val pcm: FloatArray)
            val pending = java.util.ArrayDeque<Pending>()
            var previousHead = 0
            var playbackStarted = false
            var lastProgress = 0L
            fun updateMouth() {
                val played = output.playbackHeadPosition.coerceIn(0, writtenTotal)
                val nowMs = System.nanoTime() / 1_000_000
                if (playbackStarted && nowMs - lastProgress >= 250) {
                    lastProgress = nowMs
                    onRemaining((durationMs - played * 1000L / sampleRate).coerceAtLeast(0))
                }
                while (pending.isNotEmpty() && pending.first.start + pending.first.pcm.size < played - chunk) pending.removeFirst()
                var energy = 0.0
                var count = 0
                for (part in pending) {
                    val from = maxOf(0, played - chunk - part.start)
                    val until = min(part.pcm.size, played - part.start)
                    for (i in from until until) { energy += part.pcm[i] * part.pcm[i]; count++ }
                }
                val target = if (played == previousHead) 0f else (sqrt(energy / maxOf(1, count)).toFloat() * 8f).coerceIn(0f, 1f)
                previousHead = played
                smoothed += (target - smoothed) * if (target > smoothed) .65f else .25f
                AvatarSignal.mouth = smoothed; level(smoothed)
            }
            while (!cancelled()) {
                val pcm = next { updateMouth() } ?: break
                pending.addLast(Pending(writtenTotal, pcm))
                var offset = 0
                var deadline = System.nanoTime() + 10_000_000_000L
                while (offset < pcm.size && !cancelled()) {
                    check(System.nanoTime() < deadline) { "Audio playback stalled" }
                    val count = min(chunk, pcm.size - offset)
                    val written = output.write(pcm, offset, count, AudioTrack.WRITE_NON_BLOCKING)
                    if (written < 0) error("Audio output failed: $written")
                    updateMouth()
                    if (written == 0) { Thread.sleep(4); continue }
                    offset += written; writtenTotal += written
                    deadline = System.nanoTime() + 10_000_000_000L
                }
                if (!playbackStarted && writtenTotal > 0) {
                    synchronized(lock) {
                        if (cancelled()) return
                        output.play()
                    }
                    playbackStarted = true
                    onPlaybackStarted()
                    android.util.Log.i("AILabSpeech", "audioPlaybackStarted=true prebufferSamples=$writtenTotal")
                }
            }
            val deadline = System.nanoTime() + 10_000_000_000L
            while (!cancelled() && output.playbackHeadPosition < writtenTotal) {
                check(System.nanoTime() < deadline) { "Audio playback stalled" }
                updateMouth(); Thread.sleep(10)
            }
        } finally {
            synchronized(lock) {
                track = null
                runCatching { output.stop() }; output.release()
            }
            AvatarSignal.mouth = 0f; level(0f)
        }
    }
}
