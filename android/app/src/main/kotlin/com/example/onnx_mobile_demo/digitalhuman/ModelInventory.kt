package com.example.onnx_mobile_demo.digitalhuman

import org.json.JSONObject
import java.io.File
import java.security.MessageDigest

/** Host provisioning supplies a SHA-256 manifest; no downloader exists in the app. */
class ModelInventory(val root: File) {
    fun capabilities(): Map<String, Any> = mapOf(
        "llm" to files("pocket", "config.json", "llm.mnn", "llm.mnn.weight", "llm_config.json", "tokenizer.mtok"),
        "asr" to files("x_asr", "encoder-160ms.mnn", "decoder-160ms.mnn", "joiner-160ms.mnn", "tokens.txt"),
        "tts" to ttsAvailable(),
        "live2d" to files("live2d/Hiyori", "Hiyori.model3.json", "Hiyori.moc3"),
        "modelDirectory" to root.absolutePath,
    )
    private fun files(dir: String, vararg names: String) = names.all { File(root, "$dir/$it").let { f -> f.isFile && f.length() > 0 } }

    private fun ttsAvailable(): Boolean {
        val ttsDir = "moss/MOSS-TTS-Nano-100M-ONNX"
        val tts = files(ttsDir, "browser_poc_manifest.json", "tokenizer.model",
            "tts_browser_onnx_meta.json", "moss_tts_prefill.onnx", "moss_tts_decode_step.onnx",
            "moss_tts_local_fixed_sampled_frame.onnx")
        val colocatedInt8Codec = files(ttsDir, "codec_browser_onnx_meta.json",
            "moss_audio_tokenizer_decode_step.onnx", "moss_int8_shared.data")
        val originalCodec = files("moss/MOSS-Audio-Tokenizer-Nano-ONNX", "codec_browser_onnx_meta.json",
            "moss_audio_tokenizer_decode_step.onnx", "moss_audio_tokenizer_decode_shared.data")
        val originalTtsWeights = files(ttsDir, "moss_tts_global_shared.data", "moss_tts_local_shared.data")
        return tts && ((colocatedInt8Codec && !originalTtsWeights) || (originalCodec && originalTtsWeights))
    }

    fun verify(cancelled: () -> Boolean) {
        val manifest = File(root, "manifest.json")
        require(manifest.isFile) { "Missing models/manifest.json; run tools/provision_models.ps1" }
        require(manifest.length() < 1024 * 1024) { "Oversized model manifest" }
        val entries = JSONObject(manifest.readText()).getJSONArray("files")
        val buffer = ByteArray(128 * 1024)
        val prefix = root.canonicalPath + File.separator
        val verified = HashSet<String>()
        for (i in 0 until entries.length()) {
            if (cancelled()) throw java.util.concurrent.CancellationException()
            val entry = entries.getJSONObject(i)
            val file = File(root, entry.getString("path")).canonicalFile
            require(file.path.startsWith(prefix)) { "Model path escapes root" }
            require(verified.add(file.path)) { "Duplicate model manifest entry" }
            require(file.isFile && file.length() == entry.getLong("size")) { "Missing/truncated model: ${file.name}" }
            val digest = MessageDigest.getInstance("SHA-256")
            file.inputStream().use { input ->
                while (true) {
                    if (cancelled()) throw java.util.concurrent.CancellationException()
                    val count = input.read(buffer)
                    if (count < 0) break
                    digest.update(buffer, 0, count)
                }
            }
            val hash = digest.digest().joinToString("") { "%02x".format(it.toInt() and 255) }
            require(hash == entry.getString("sha256")) { "Checksum mismatch: ${file.name}" }
        }
        // No unverified graph, weights, tokenizer or avatar resource may be consumed.
        root.walkTopDown().filter { it.isFile && it != manifest }.forEach {
            require(it.canonicalPath in verified) { "Unverified model resource: ${it.name}" }
        }
    }
}
