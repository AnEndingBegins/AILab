package com.example.onnx_mobile_demo.digitalhuman
import androidx.annotation.Keep
/** All model calls except prepare/interrupt belong to the inference worker. */
@Keep
object NativeModels {
    init { System.loadLibrary("ailab_native") }
    external fun prepare()
    external fun load(path: ByteArray)
    external fun generate(prompt: ByteArray, history: Array<ByteArray>, callback: TextCallback)
    external fun interrupt()
    external fun release()
    external fun tokenize(path: ByteArray, text: ByteArray): IntArray
}
@Keep
interface TextCallback { fun onText(text: ByteArray) }
