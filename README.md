# AILab-MNN

离线本地数字人聊天 Demo，分支 `AILab-MNN`。保留原启动动画、Riverpod、GoRouter 和 MVVM 基础结构。旧 OCR、景点、记忆与 llama.cpp 实验入口已移除。

```text
麦克风 → X-ASR → 文本 → MNN-Pocket-0.3B → 回复文本
                                             ↓
                                  MOSS-TTS-Nano → PCM → 扬声器
                                                    ↓ RMS
                                        Cubism / Hiyori 口型
```

Android 原生模块使用 Kotlin + C++，ARM64，Android 7.0+。构建 APK 时从本机 `work/models-int8/deployment` 打包模型；安装后首次进入聊天页自动校验并复制到应用私有目录，运行和对话均不联网，也不需要电脑连接手机导入。模型二进制不提交到 Git，克隆后需按集成说明准备模型包再构建。iOS 当前仅有明确报错的通道入口，尚未移植原生执行链，不能作为可用功能发布。

## 构建

本机 Flutter 路径配置在 `android/local.properties`。准备 Android SDK、NDK `28.2.13676358`、CMake `3.22.1`、Git 和 PowerShell。

```powershell
./tools/setup_native.ps1 -ProxyUrl http://127.0.0.1:7890
./tools/provision_models.ps1 -ProxyUrl http://127.0.0.1:7890 -SourceOnly
python -m venv work/asr-convert-env
./work/asr-convert-env/Scripts/python.exe -m pip install -r tools/asr-convert-requirements.txt
./work/asr-convert-env/Scripts/python.exe tools/convert_x_asr_fp16.py
./tools/provision_models.ps1 -ProxyUrl http://127.0.0.1:7890
python tools/quantize_models_int8.py
./tools/build_android.ps1 -ProxyUrl http://127.0.0.1:7890
```

INT8 部署包位于 `work/models-int8/deployment`，含 SHA-256 清单；按集成说明运行 `tools/quantize_models_int8.py` 生成。不要把 `work/`、模型权重或 Cubism Core 二进制加入 Git。当前模型包约 580 MiB，APK 约 623 MiB。卸载应用会删除已安装模型。

## 代码

- `lib/features/home/presentation/startup_page.dart`：原启动动画。
- `lib/features/digital_human`：聊天界面、Riverpod ViewModel、会话状态。
- `lib/plugins/models/digital_human`：Platform Channel 边界。
- `android/app/src/main/kotlin/.../digitalhuman`：推理队列、音频、模型校验与 Flutter 纹理渲染。
- `native/ailab_mnn`：MNN 文本推理、SentencePiece、Cubism 渲染。
- `tools/model_sources.json`：模型仓库、固定修订和下载文件白名单。

详情见 [架构](ARCHITECTURE.md) 与 [集成说明](docs/AILab-MNN.md)。测试命令：`flutter analyze`、`flutter test`、`flutter test integration_test/digital_human_test.dart -d <serial>`。

本分支只使用官方 Hiyori 样例做技术验证。Cubism SDK/Core 与样例数据各自保留上游条款；免费样例并不意味着所有场景都可不受限制地分发。模型和运行库分别按其上游许可证使用。
