package com.example.onnx_mobile_demo.digitalhuman

import androidx.annotation.Keep

/** All operations, including release, belong to the inference worker. */
@Keep
object NativeAsr {
    init { System.loadLibrary("ailab_native") }
    external fun create(path: ByteArray): Long
    external fun accept(handle: Long, pcm: FloatArray, finished: Boolean): ByteArray
    external fun endpoint(handle: Long): Boolean
    external fun release(handle: Long)
}
