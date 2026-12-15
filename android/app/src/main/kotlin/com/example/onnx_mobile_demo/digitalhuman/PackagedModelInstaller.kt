package com.example.onnx_mobile_demo.digitalhuman

import android.content.Context
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.File
import java.io.FileOutputStream
import java.security.MessageDigest
import java.util.concurrent.CancellationException

/** Installs the immutable, build-time packaged model bundle into app-private files. */
internal class PackagedModelInstaller(private val context: Context, private val destination: File) {
    fun installIfNeeded(cancelled: () -> Boolean) {
        val packagedManifest = context.assets.open("models/manifest.json").bufferedReader().use { it.readText() }
        if (File(destination, "manifest.json").let { it.isFile && it.readText() == packagedManifest }) return

        val staging = File(destination.parentFile, "models.installing")
        val backup = File(destination.parentFile, "models.previous")
        staging.deleteRecursively()
        backup.deleteRecursively()
        check(staging.mkdirs()) { "Cannot create model staging directory" }
        try {
            val entries = JSONObject(packagedManifest).getJSONArray("files")
            val buffer = ByteArray(256 * 1024)
            val prefix = staging.canonicalPath + File.separator
            for (index in 0 until entries.length()) {
                if (cancelled()) throw CancellationException()
                val entry = entries.getJSONObject(index)
                val relative = entry.getString("path")
                val output = File(staging, relative).canonicalFile
                require(output.path.startsWith(prefix)) { "Invalid packaged model path: $relative" }
                check(output.parentFile?.mkdirs() == true || output.parentFile?.isDirectory == true) {
                    "Cannot create model directory for $relative"
                }
                val digest = MessageDigest.getInstance("SHA-256")
                var copied = 0L
                context.assets.open("models/$relative").use { raw ->
                    BufferedInputStream(raw, buffer.size).use { input ->
                        BufferedOutputStream(FileOutputStream(output), buffer.size).use { out ->
                            while (true) {
                                if (cancelled()) throw CancellationException()
                                val count = input.read(buffer)
                                if (count < 0) break
                                out.write(buffer, 0, count)
                                digest.update(buffer, 0, count)
                                copied += count
                            }
                        }
                    }
                }
                val hash = digest.digest().joinToString("") { "%02x".format(it.toInt() and 0xff) }
                require(copied == entry.getLong("size")) { "Packaged model size mismatch: $relative" }
                require(hash == entry.getString("sha256")) { "Packaged model checksum mismatch: $relative" }
            }
            File(staging, "manifest.json").writeText(packagedManifest)
            if (destination.exists()) check(destination.renameTo(backup)) { "Cannot replace old model directory" }
            if (!staging.renameTo(destination)) {
                if (backup.exists()) backup.renameTo(destination)
                error("Cannot activate packaged model directory")
            }
            backup.deleteRecursively()
        } catch (error: Throwable) {
            staging.deleteRecursively()
            if (!destination.exists() && backup.exists()) backup.renameTo(destination)
            throw error
        }
    }
}
