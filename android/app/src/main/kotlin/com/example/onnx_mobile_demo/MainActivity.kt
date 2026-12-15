package com.example.onnx_mobile_demo

import com.example.onnx_mobile_demo.digitalhuman.InferenceCoordinator
import com.example.onnx_mobile_demo.digitalhuman.AvatarTextureRenderer
import com.example.onnx_mobile_demo.digitalhuman.AvatarSignal
import androidx.annotation.NonNull
import android.Manifest
import android.content.pm.PackageManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Channel registration only; inference and rendering have separate owners. */
class MainActivity : FlutterActivity() {
    private val methodName = "ailab_mnn/native"
    private val eventName = "ailab_mnn/events"
    private var eventSink: EventChannel.EventSink? = null
    private lateinit var coordinator: InferenceCoordinator
    private lateinit var avatarRenderer: AvatarTextureRenderer
    private var methods: MethodChannel? = null
    private var events: EventChannel? = null
    private var microphoneResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(@NonNull flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        coordinator = InferenceCoordinator(applicationContext) { eventSink?.success(it) }
        val avatarEntry = flutterEngine.renderer.createSurfaceTexture()
        avatarRenderer = AvatarTextureRenderer(avatarEntry, coordinator::avatarError, resources.displayMetrics.widthPixels, resources.displayMetrics.heightPixels)
        methods = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, methodName)
        methods!!
            .setMethodCallHandler { call: MethodCall, result: MethodChannel.Result ->
                when (call.method) {
                    "benchmarkSpeech" -> if (applicationInfo.flags and android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE != 0) coordinator.benchmarkSpeech(result, call.argument<String>("text") ?: "你好，我是你的离线助手。", call.argument<String>("voice") ?: "Junhao") else result.notImplemented()
                    "capabilities" -> result.success(coordinator.capabilities() + ("avatarTextureId" to avatarRenderer.textureId))
                    "tapAvatar" -> { avatarRenderer.tap(); result.success(null) }
                    "avatarVisible" -> { avatarRenderer.setVisible(call.argument<Boolean>("visible") ?: false); result.success(null) }
                    "requestMicrophone" -> {
                        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
                            result.success(true)
                        } else if (microphoneResult != null) {
                            result.error("BUSY", "Microphone permission dialog already open", null)
                        } else {
                            microphoneResult = result
                            requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), 1701)
                        }
                    }
                    "initialize" -> coordinator.initialize(call.argument<String>("session") ?: "", object : MethodChannel.Result {
                        override fun success(value: Any?) {
                            avatarRenderer.load(java.io.File(coordinator.root, "live2d/Hiyori"))
                            val caps = (value as? Map<*, *>)?.entries
                                ?.associate { it.key.toString() to it.value } ?: coordinator.capabilities()
                            result.success(caps + ("avatarTextureId" to avatarRenderer.textureId))
                        }
                        override fun error(code: String, message: String?, details: Any?) = result.error(code, message, details)
                        override fun notImplemented() = result.notImplemented()
                    })
                    "generate" -> coordinator.generate(call.argument<String>("session") ?: "", call.argument<String>("prompt") ?: "", call.argument<Boolean>("speech") ?: true, result)
                    "startAsr" -> coordinator.startAsr(call.argument<String>("session") ?: "", result)
                    "stopAsr" -> { coordinator.stopAsr(); result.success(null) }
                    "setExpression" -> { AvatarSignal.smile = call.argument<String>("name") == "smile"; result.success(null) }
                    "interrupt" -> coordinator.interrupt(call.argument<String>("session"), result)
                    "dispose" -> coordinator.dispose(call.argument<String>("session"), result)
                    else -> result.notImplemented()
                }
            }
        events = EventChannel(flutterEngine.dartExecutor.binaryMessenger, eventName)
        events!!
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) { eventSink = events }
                override fun onCancel(arguments: Any?) { eventSink = null }
            })
    }

    override fun onPause() {
        if (::coordinator.isInitialized) coordinator.interrupt(null)
        if (::avatarRenderer.isInitialized) avatarRenderer.setPaused(true)
        super.onPause()
    }
    override fun onResume() {
        super.onResume()
        if (::avatarRenderer.isInitialized) avatarRenderer.setPaused(false)
    }
    override fun onTrimMemory(level: Int) {
        if (::coordinator.isInitialized) coordinator.trimMemory(level)
        super.onTrimMemory(level)
    }
    override fun onDestroy() {
        microphoneResult?.success(false)
        microphoneResult = null
        if (::coordinator.isInitialized) coordinator.dispose(null)
        if (::avatarRenderer.isInitialized) avatarRenderer.close()
        eventSink = null
        methods?.setMethodCallHandler(null)
        events?.setStreamHandler(null)
        super.onDestroy()
    }
    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == 1701) {
            microphoneResult?.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            microphoneResult = null
        }
    }
}
