# Native runtime

`CMakeLists.txt` builds MNN, Kaldi native Fbank, SentencePiece and Cubism for Android ARM64 from the pinned local SDKs prepared by `tools/setup_native.ps1`.

`asr/android_asr.cpp` owns three FP16-storage X-ASR graphs, 117 streaming inputs, cache feedback and greedy decoding. All ASR sessions have one worker owner and are destroyed after recording. `AILAB_BUILD_ASR_SMOKE=ON` additionally builds an adb-only PCM16 runner; this executable is not packaged in the app.

`android_jni.cpp` owns the text model boundary. `mnn/` has text-only inference; `live2d/android_avatar.cpp` owns GL rendering only. All model mutations run on the Kotlin process-wide inference executor; all avatar resources run on their GL thread.

No models or SDK binaries are committed. See `docs/AILab-MNN.md` for dependencies, ownership and platform limitations.
