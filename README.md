#本应用主要用于探索AI应用开发及测试
#主分支main及轻量MNN分支

# Offline Flutter AI Demo

A Flutter demonstration app for on-device OCR and Chinese speech recognition on Android and iOS. Images and audio are processed on the phone; no network connection is needed at runtime.

## Features

- **OCR test page:** choose a photo or take one, view detected text regions and confidence, and copy the recognized text.
- **ASR test page:** capture microphone audio and see Chinese transcription update while speaking.
- **Home page:** routes to each feature's standalone test page.

OCR uses PP-OCRv6 tiny detection and recognition models through `flutter_paddle_ocr_v5`, ONNX Runtime and OpenCV. ASR uses sherpa-onnx with the streaming Zipformer Chinese 14M INT8 model. Both models are bundled with the app; first launch copies them to application support storage.

## Architecture

The app uses `go_router` for navigation and Riverpod for dependency/state management. Feature screens live under `lib/features/<feature>/presentation`, with ViewModels, Repository contracts and data implementations grouped by feature. Shared foundations are in `lib/core` (`BasePage`, `BaseState`, `BaseViewModel`, design tokens and common widgets); on-device model integrations are grouped under `lib/plugins/models/<model>`. See [ARCHITECTURE.md](ARCHITECTURE.md) for responsibilities and extension guidance.

## Run

```sh
flutter pub get
flutter devices
flutter run -d <device-id>
```

Requirements:

- Android: ARM64 phone, Android 7 (API 24) or later, NDK 28.2.13676358, Android SDK licenses accepted. The Android build is configured for `arm64-v8a` only, so typical x86 emulators are not supported. First native build may download Gradle, ONNX Runtime, sherpa-onnx and OpenCV.
- iOS: macOS with Xcode and CocoaPods, iOS 16.4 or later. Test on a real iPhone; the OCR plugin's bundled OpenCV framework lacks an arm64 simulator slice. Set an Apple development team for device signing. Windows cannot build iOS.
- Microphone access is requested when starting the ASR page.

The sample Android release uses the debug signing key. Set a unique application ID and a release signing configuration before publishing.

## Models and licenses

The active OCR models come from PaddleOCR's PP-OCRv6 tiny inference archives:

- https://paddle-model-ecology.bj.bcebos.com/paddlex/official_inference_model/paddle3.0.0/PP-OCRv6_tiny_det_onnx_infer.tar
- https://paddle-model-ecology.bj.bcebos.com/paddlex/official_inference_model/paddle3.0.0/PP-OCRv6_tiny_rec_onnx_infer.tar

PaddleOCR and `flutter_paddle_ocr_v5` use Apache-2.0 licenses. OCR model and dictionary fingerprints are pinned in `lib/plugins/models/ocr/ocr_model_store.dart` (the old path remains as a compatibility export).

The ASR model is `csukuangfj/sherpa-onnx-streaming-zipformer-zh-14M-2023-02-23`, provided under Apache-2.0. Its encoder, decoder and joiner are INT8 assets. sherpa-onnx is also Apache-2.0. Sources and license details are in `assets/models/asr/README.md` and `assets/licenses/`.

Earlier PP-OCRv4 assets and an addition model remain in `assets/models/` for reference; they are not bundled by this app.

## 离线对话和本地记忆

首页进入“端侧对话与记忆”，点击右上角下载按钮，选择“下载并加载”。模型约 507 MB，下载到 App 私有目录，不包含在 APK 内。完成 SHA-256 校验后自动加载，即可在当前页面对话，无需重启。关闭模型弹窗或退出对话页不会中止下载；生成中退出会取消当前生成。重启 App 后进入对话页，会校验并加载已下载的模型。

- 模型：`unsloth/Qwen3.5-0.8B-GGUF`，`Qwen3.5-0.8B-Q4_0.gguf`。
- 固定 revision：`6ab461498e2023f6e3c1baea90a8f0fe38ab64d0`。
- 大小：507154688 字节。
- SHA-256：`444406ddd926550c724ec18d5120a9d40ded44908a063b0e66e9a7e5464c652c`。
- 下载中断保留 `.part` 文件，再次点击支持续传；已下载的完整模型在重试时优先校验和加载。
- 对话文本和 BGE 向量保存在 SQLite，重新打开 App 后仍可检索。最近对话作为上下文，相关旧记忆作为参考提供给模型；输入上下文会裁减，避免无限增长。
- 语音按钮进入离线转写，确认文字后回到对话页发送。实时天气需要另行接入数据源，本地模型无法凭空获得实时天气。
- 小模型仍可能答错，记忆检索引用会显示在回复下方，便于核对。

## Windows 代理构建

在项目根目录执行：

```powershell
.\tools\build_android.ps1
# 或显式指定当前代理并构建 Release
.\tools\build_android.ps1 -ProxyUrl http://127.0.0.1:7890 -Release
```

脚本读取系统简单 HTTP 代理配置，先用 curl 下载 ARM64 llama.cpp 原生包并核对固定 SHA-256，再交给 Flutter 构建。只在当前脚本进程内设置环境变量，结束后恢复。Gradle 缓存沿用 `F:\AndroidCache\.gradle`，不改变版本。`pubspec.yaml` 使用官方 hooks 配置仅打包 `llama_cpp`，避免额外下载 LiteRT-LM。

电脑代理不会自动传给手机。手机下载需要手机本身能访问 Hugging Face；VPN 应包含此 App 的流量。USB 实机自动测试可通过 `adb reverse tcp:7890 tcp:7890` 配合测试专用参数转发电脑代理：

```powershell
flutter drive --keep-app-running --driver=test_driver/integration_test.dart --target=integration_test/chat_flow_test.dart -d <device-id> --dart-define=TEST_MODEL_PROXY=127.0.0.1:7890
```

此代理仅测试入口启用，普通 App 不会连接手机本地 7890 端口。测试会下载模型并写入明确标注的测试对话，覆盖天气提问、12 条插话、回忆检索、生成中退出页面。测试完需重新构建并安装 `lib/main.dart` 的普通 APK。必须传入 `--keep-app-running` 才能保留应用和数据；默认的 `flutter drive` 和 `flutter test -d` 都可能在结束时卸载测试 App，删除模型和本地记忆。自动测试通过页面发送回调提交文字；真实键盘和麦克风输入仍需人工验收。12 条插话直接写入记忆数据库，用于验证旧消息移出最近 20 条上下文后的检索，并非 12 轮模型生成。

重启持久化验证（先完成上述流程，保留应用数据）：

```powershell
adb -s <device-id> shell am force-stop com.example.onnx_mobile_demo
flutter drive --keep-app-running --driver=test_driver/integration_test.dart --target=integration_test/chat_persistence_test.dart -d <device-id>
```
