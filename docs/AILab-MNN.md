# 集成与限制

## 固定依赖

| 组件 | 版本或修订 | 用途 |
| --- | --- | --- |
| MNN | `65b14fd142563977f72bb140bede48f487a65877` | Pocket 文本推理，CPU 两线程 |
| SentencePiece | `17d7580d6407802f85855d2cc9190634e2c95624` / 0.2.0 | MOSS 文本 tokenization |
| Cubism Native | 5-r.5 | OpenGL ES2 / 官方 Hiyori |
| kaldi-native-fbank | `c23abc7fedc2ab00802e5d8cc8e335b35cd6e526` | X-ASR 80维流式特征 |
| ONNX Runtime Android | 1.20.0 | MOSS 四个 ONNX sessions |
| MOSS Kotlin 示例 | `dc75ef90620157bc73cd2950614c79b4eba3ee01` | 增加取消、异常释放、PCM 输出 |
| NDK / CMake | 28.2.13676358 / 3.22.1 | 仅 ARM64 |

X-ASR 使用作者公开的 160ms ONNX 推理图，MNNConvert 3.6.2 `--fp16` 转换后由 MNN 执行。保留全部流式缓存接口；采用与 sherpa greedy search 一致的每帧单 token 策略。FP16 是权重存储格式，目前运行时使用 high precision，与验证配置保持一致；不能据此声称 RAM 减半。Pocket 使用官方 INT4 MNN 权重。MOSS 仍使用官方 ONNX 导出，尚未量化，因此 ORT 仍是必要依赖。

转换结果位于 `work/x_asr_mnn/fp16`：encoder 284.5 MiB、decoder 5.4 MiB、joiner 4.9 MiB。`validation.json` 记录八轮各自缓存回传的数值检查和文件哈希；`speech-parity.json` 记录真实音频对比。三段中文样例的 token 与原 ONNX 完全一致；这不是标注语料上的 CER 测评。Android ARM64 的原生 runner 已成功运行一段同源语音。

## 文件路径

```text
work/                        仅开发机，不入 Git
  MNN/                       固定源代码
  sentencepiece/             固定源代码
  cubism-sdk/CubismSdkForNative-5-r.5/
  kaldi-native-fbank/         固定源代码
  models/                    原始 ONNX / 其他上游文件
  x_asr_mnn/fp16/             转换输出和验证报告
  models-fp16/               导入手机的完整内容
    manifest.json
    pocket/                  config.json、llm_config.json、llm.mnn、llm.mnn.weight、tokenizer.mtok
    x_asr/                   encoder/decoder/joiner-160ms.mnn、tokens.txt
    moss/
      MOSS-TTS-Nano-100M-ONNX/      三个执行图、两份 .data、tokenizer、manifest/meta
      MOSS-Audio-Tokenizer-Nano-ONNX/ codec decode_step 图、.data、meta；decode_full 仅调试对照
    live2d/Hiyori/            官方完整样例目录
```

Android 安装包在构建时将 `work/models-int8/deployment` 放入 APK 的 `assets/models/`。首次进入聊天页时，应用自动将 110 个模型资源分块复制到内部私有目录 `files/models`，边复制边检查清单中的文件大小和 SHA-256，完成后原子切换目录；不请求存储权限、不需要电脑导入、不发起网络请求。后续启动复用已安装资源。卸载或清除应用数据会删除私有副本；重新安装后会从 APK 自动恢复。

模型文件白名单、上游修订见 `tools/model_sources.json`。脚本对 LFS 文件验证上游 SHA-256，对小文件验证 Git blob SHA-1，再生成手机使用的 SHA-256 清单。校验防止损坏，不构成对恶意修改者的签名信任链。

## 生命周期与内存

不能用权重文件大小代表 RAM 峰值。X-ASR FP16 编码器约 298 MB，Pocket 权重约 171 MB，MOSS global/local 数据约 441/230 MB，codec 约 44 MB；prefill 和 decode session 可能各持有一份 global 权重。纹理、KV、激活和 ORT 临时张量还会增加内存。ASR→LLM→TTS 串行释放可降低并存，但不保证低内存手机可用。

MOSS 四个 session 在同一回复内复用，关闭 CPU arena / memory pattern，避免各 session 持有不同阶段的峰值临时缓冲；关闭线程空转避免多个线程池竞争。结果、KV 缓存和 session 均由 use/finally 管理，部分初始化失败也回滚。回复结束、打断或退出后关闭整个 TTS engine，不在页面长期缓存权重。长输入、长回复、音频长度与播放等待均设上限。

TTS 首批 6 帧（480ms）解码后进入播放缓冲，后续每 12 帧解码一次；至少预缓冲 3 个 PCM 块再启动 AudioTrack，最多排队 6 块（约 1.2 MB）。播放线程拥有 AudioTrack，推理线程在播放释放后才报告 idle。口型读取实际播放位置，等待下一块音频时回落到闭嘴。每个文本段独立重置 codec 状态，Direct ByteBuffer 避免初始化缓存时 JNI 逐元素复制。短句先合并，默认使用官方 Xiaoyu 音色；按文本长度限制异常续写，但此上限可能截断异常慢速语音，不等同于已消除模型幻觉。

四个 ONNX TTS session 在聊天页面前台期间保温复用，离开页面或进入后台时关闭。这样会让空闲聊天页保留模型内存。Pocket 在单次 LLM 推理结束后释放；开始 TTS 时不会与 Pocket 同时运行，但下次提问加载 Pocket 时，保温的 TTS session 仍驻留。真机这段流程 PSS 约 1.83 GiB，因此需按设备内存等级评估。

后台立即停声音/录音，并请求推理停止。单个推理调用结束前不能安全销毁资源，勿在 UI 主线程强制 free。GL 所有销毁都提交到 GL 线程。重复进入不复用已释放指针，不并发初始化多个 LLM。

## 已知问题

1. iOS 原生执行链尚未移植；目前会返回 `NATIVE_NOT_INSTALLED`，没有云端回退。完整 iOS 支持需要 macOS/Xcode、MNN/Cubism iOS 构建、ASR/ORT 框架与 AVAudioSession，不能以 Android 验证替代。
2. Windows 开发机不能验证 iOS 编译与音频后台行为。
3. ARM64 真机限定；x86 模拟器不能运行本包。Flutter debug 的 buildType ABI 与 CMake ABI 都需限制，不能只改 defaultConfig。
4. 模型导出和 tokenizer 必须与固定修订匹配；不要混用 MNN、ONNX、GGUF。
5. MOSS 已支持分块合成和播放，但当前手机 CPU 合成仍慢于音频时长，可能有播放间隙；冷加载约 3.5 秒尚未消除。不能声称完全实时。短句重复、长句准确性仍受模型和音色影响。
6. ASR 和扬声器分时使用；不支持边播边听或自动语音唤醒。无实时天气/联网数据能力。
7. 保留 debug/profile 网络权限供 Flutter 调试器连接；release manifest 无 INTERNET 权限，推理代码无网络客户端。
8. Hiyori 及 Cubism/Core 的许可证各自适用，Demo 范围之外发布前需核对，不能简单视为 Apache 模型资产。
9. 首次安装包约 623 MiB，首次进入聊天页还会自动准备约 585 MiB 的私有模型副本，设备需预留约 1.2 GiB 空间；首次复制时聊天页初始化会等待校验完成。普通侧载 APK 可以安装，发布到应用商店前需按商店的单包体积规则改用商店支持的资源交付机制。iOS 端尚未实现相同的随包交付和推理链路。

## 验证

```powershell
flutter analyze
flutter test
flutter test integration_test/digital_human_test.dart -d <serial>
```

集成测试涵盖启动导航、文本生成、TTS 完成、主动停止、麦克风开启/停止、页面退出重进。录音测试需要预先允许麦克风，安静环境仅验证录音释放，不能证明转写准确率。另需结合 adb logcat 和 dumpsys meminfo 检查 native 崩溃与前后台资源。

### 2026-12-15 Android 实测

- 静态检查、6 项单元/布局测试通过；真机完整对话、播放打断、录音停止、播放时退出重进通过。
- 实机日志确认每条播报复用同一组 TTS session；首条创建约 3.8 秒，暖机后的下一条跳过 session 加载，`firstPCM` 约 1.45 秒。该计时从 TTS 阶段开始，不包含 LLM 思考时间；首条 AudioTrack 实际启动约 7.9 秒，暖机短句约 4.6 秒。
- 预缓冲后测得的连续播放队列等待为 0ms（测试的两句短回复）；多句测试覆盖非语音请求、语音请求、打断与重进。更长回复仍需继续收集实机播放听感。
- 5 组 Xiaoyu 短中长句均自然 EOS；“你好。”原 Junhao 重复生成，Xiaoyu 为 8 帧/640ms，ASR 回转为“你好”。回转不是人工听感评测，部分较长句子回转丢失末字，不能据此保证全部音质和准确率。
- 固定短句旧路径首次出声约 8.1 秒；流式新路径约 4.5–4.8 秒。普通页面短问答约 5.5 秒，受前一阶段、设备温度和线程调度影响。并非合成吞吐提升 40%；冷加载和低于实时的 CPU 合成仍存在。
- 普通 debug App 同一“你好！”回复：关闭 arena 前采样峰值约 1.90 GiB，关闭后约 1.82 GiB，合成 2555/2618ms；播完 PSS 回落约 500 MiB。不是全机型内存上界，也不构成长期无泄漏证明。
- 普通 App 已安装，模型保留外置目录。`work/ailab-chat.png` 为全屏数字人和透明对话记录实机截图。

## 上游

- MNN：<https://github.com/alibaba/MNN>
- Pocket：<https://huggingface.co/taobao-mnn/MNN-Pocket-0.3B-MNN>
- X-ASR：<https://huggingface.co/GilgameshWind/X-ASR-zh-en>
- MOSS：<https://github.com/OpenMOSS/MOSS-TTS-Nano>
- sherpa：<https://github.com/k2-fsa/sherpa-onnx>
- Cubism：<https://www.live2d.com/en/sdk/download/native/>

## 2026-12-15 INT8 离线量化

新增可复现转换脚本 `tools/quantize_models_int8.py`，输出放在 `work/models-int8/deployment`，不会覆盖 `work/models-fp16` 或原始 ONNX。

- MOSS TTS 的 prefill、decode、local-frame 三图，以及音频解码 full/step 两图，使用 ONNX Runtime per-channel dynamic QInt8 对 MatMul/Gemm 权重离线量化；五张图共享去重后的 `moss_int8_shared.data`。MOSS 仍使用 ONNX Runtime CPU 执行。
- X-ASR 三张图从原始 ONNX 转为 MNN 3.6.2 `weightQuantBits=8`。这是 INT8 权重存储量化；没有校准数据，因此不宣称激活也全为 INT8。运行时激活精度由 MNN session 配置决定。
- MNN-Pocket 保持官方 INT4，Live2D 资源保持原样。
- 量化模型已纳入 Android APK 的安装资源，构建时从本地 `work/models-int8/deployment` 自动打包；安装后首次进入聊天页自动校验并复制到应用私有目录。APK 内模型不压缩，避免首次解包时再消耗 CPU。构建机需先准备模型目录；该大体积目录不提交到 Git。

质量核对：X-ASR INT8 MNN 与原始 ONNX 在 5 段中文/英文测试音频上逐 token 一致，其中包括 3 段 AISHELL 样例。该结果是转换前后 parity，不是标注语料 CER 测评。MOSS 五个量化 ONNX 图通过 ONNX checker 和桌面 ORT CPU session 创建；语音听感、端侧耗时和内存仍需 Android 实机验证。


### Android 随包安装验证

- `flutter build apk --release --target-platform android-arm64` 成功，产物 `build/app/outputs/flutter-apk/app-release.apk`，约 623 MiB。
- 对 APK 内清单逐项核对：110 个文件均存在且体积匹配，模型资源合计 612,713,330 字节。
- Debug APK 已编译成功。真机安装被 Android 返回 `INSTALL_FAILED_USER_RESTRICTED`，因此本轮未能完成真机首次自动复制和离线对话复测；设备允许安装后可直接安装该 APK 验证。
