package com.example.onnx_mobile_demo.digitalhuman

import android.opengl.EGL14
import android.opengl.EGLConfig
import android.opengl.EGLContext
import android.opengl.EGLDisplay
import android.opengl.EGLSurface
import android.opengl.GLES20
import android.graphics.SurfaceTexture
import android.util.Log
import io.flutter.view.TextureRegistry
import java.io.File
import java.util.concurrent.atomic.AtomicBoolean
import java.util.concurrent.atomic.AtomicReference
import kotlin.math.max

/** Renders Cubism into Flutter's registered SurfaceTexture, so Flutter composites
 * the avatar and its chat controls in one scene. EGL and the Cubism model are
 * created, used, and destroyed on this dedicated thread only.
 */
class AvatarTextureRenderer(
    entry: TextureRegistry.SurfaceTextureEntry,
    private val onError: (String) -> Unit,
    width: Int,
    height: Int,
) : AutoCloseable {
    val textureId: Long = entry.id()
    private val textureEntry = entry
    private val surfaceTexture: SurfaceTexture = entry.surfaceTexture()
    private val requestedDirectory = AtomicReference<File?>(null)
    private val paused = AtomicBoolean(false)
    private val pageVisible = AtomicBoolean(false)
    private val closed = AtomicBoolean(false)
    private val motionRequested = AtomicBoolean(false)
    @Volatile private var frameWidth = max(1, width)
    @Volatile private var frameHeight = max(1, height)
    private val thread = Thread(::renderLoop, "ailab-live2d-gl").apply {
        isDaemon = true
        start()
    }

    init {
        surfaceTexture.setDefaultBufferSize(frameWidth, frameHeight)
    }

    fun load(directory: File) {
        requestedDirectory.set(directory)
    }

    fun setPaused(value: Boolean) {
        paused.set(value)
    }

    fun setVisible(value: Boolean) {
        pageVisible.set(value)
    }

    fun resize(width: Int, height: Int) {
        frameWidth = max(1, width)
        frameHeight = max(1, height)
        surfaceTexture.setDefaultBufferSize(frameWidth, frameHeight)
    }

    fun tap() {
        motionRequested.set(true)
    }

    private fun renderLoop() {
        var display: EGLDisplay = EGL14.EGL_NO_DISPLAY
        var context: EGLContext = EGL14.EGL_NO_CONTEXT
        var eglSurface: EGLSurface = EGL14.EGL_NO_SURFACE
        var model = 0L
        var loadedDirectory: File? = null
        var lastFrame = 0L
        try {
            display = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY)
            check(display != EGL14.EGL_NO_DISPLAY) { "eglGetDisplay failed" }
            val versions = IntArray(2)
            check(EGL14.eglInitialize(display, versions, 0, versions, 1)) { "eglInitialize failed" }
            val configAttrs = intArrayOf(
                EGL14.EGL_RENDERABLE_TYPE, EGL14.EGL_OPENGL_ES2_BIT,
                EGL14.EGL_SURFACE_TYPE, EGL14.EGL_WINDOW_BIT,
                EGL14.EGL_RED_SIZE, 8, EGL14.EGL_GREEN_SIZE, 8,
                EGL14.EGL_BLUE_SIZE, 8, EGL14.EGL_ALPHA_SIZE, 8,
                EGL14.EGL_NONE,
            )
            val configs = arrayOfNulls<EGLConfig>(1)
            val count = IntArray(1)
            check(EGL14.eglChooseConfig(display, configAttrs, 0, configs, 0, 1, count, 0) && count[0] > 0) {
                "No RGBA EGL config available"
            }
            val contextAttrs = intArrayOf(EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE)
            context = EGL14.eglCreateContext(display, configs[0], EGL14.EGL_NO_CONTEXT, contextAttrs, 0)
            check(context != EGL14.EGL_NO_CONTEXT) { "eglCreateContext failed" }
            val surfaceAttrs = intArrayOf(EGL14.EGL_NONE)
            eglSurface = EGL14.eglCreateWindowSurface(display, configs[0], surfaceTexture, surfaceAttrs, 0)
            check(eglSurface != EGL14.EGL_NO_SURFACE) { "eglCreateWindowSurface failed" }
            check(EGL14.eglMakeCurrent(display, eglSurface, eglSurface, context)) { "eglMakeCurrent failed" }
            GLES20.glPixelStorei(GLES20.GL_UNPACK_ALIGNMENT, 1)

            while (!closed.get()) {
                if (paused.get() || !pageVisible.get()) {
                    Thread.sleep(80)
                    lastFrame = 0L
                    continue
                }
                val targetDirectory = requestedDirectory.get()
                if (model == 0L && targetDirectory != null) {
                    model = NativeAvatar.create(targetDirectory.absolutePath)
                    check(model != 0L) { "Cubism returned an empty model" }
                    loadedDirectory = targetDirectory
                    Log.i("AILabAvatar", "textureModelLoaded dir=${targetDirectory.absolutePath}")
                }
                if (motionRequested.getAndSet(false) && model != 0L) {
                    NativeAvatar.motion(model, "TapBody", 0)
                }
                val now = System.nanoTime()
                val dt = if (lastFrame == 0L) 0f else ((now - lastFrame) / 1e9).toFloat().coerceIn(0f, .05f)
                lastFrame = now
                NativeAvatar.draw(model, frameWidth, frameHeight, dt, AvatarSignal.mouth, AvatarSignal.smile)
                if (!EGL14.eglSwapBuffers(display, eglSurface)) {
                    val error = EGL14.eglGetError()
                    if (error != EGL14.EGL_BAD_SURFACE && error != EGL14.EGL_CONTEXT_LOST) {
                        Log.w("AILabAvatar", "eglSwapBuffers failed: 0x${Integer.toHexString(error)}")
                    }
                }
                Thread.sleep(24)
            }
        } catch (error: InterruptedException) {
            Thread.currentThread().interrupt()
        } catch (error: Throwable) {
            Log.e("AILabAvatar", "Flutter texture renderer failed", error)
            onError(error.message ?: error.javaClass.simpleName)
        } finally {
            if (display != EGL14.EGL_NO_DISPLAY) {
                if (context != EGL14.EGL_NO_CONTEXT && eglSurface != EGL14.EGL_NO_SURFACE) {
                    EGL14.eglMakeCurrent(display, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_SURFACE, EGL14.EGL_NO_CONTEXT)
                }
                if (eglSurface != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(display, eglSurface)
                if (context != EGL14.EGL_NO_CONTEXT) EGL14.eglDestroyContext(display, context)
                EGL14.eglTerminate(display)
            }
            if (model != 0L) NativeAvatar.release(model)
            Log.i("AILabAvatar", "textureRendererReleased model=${loadedDirectory != null}")
        }
    }

    override fun close() {
        if (!closed.compareAndSet(false, true)) return
        thread.interrupt()
        thread.join(1500)
        textureEntry.release()
    }
}
