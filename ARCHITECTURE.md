# 架构

```text
DemoApp / ProviderScope / GoRouter
  StartupPage（保留动画） → DigitalHumanPage（BasePage / BaseState）
    DigitalHumanViewModel（BaseViewModel / autoDispose）
      session UUID、有限消息列表、状态、停止、权限请求
        NativeDigitalHumanBridge
          MethodChannel: ailab_mnn/native
          EventChannel:  ailab_mnn/events
            MainActivity（通道注册、生命周期、麦克风权限）
              InferenceCoordinator（进程内单工作线程）
                ModelInventory → 本地文件及 SHA-256 校验
                OfflineAudio → NativeAsr JNI → X-ASR MNN FP16 / Kaldi Fbank
                             → AudioRecord / AudioTrack
                NativeModels JNI → MnnPocketEngine / SentencePiece
                MossOnnxDemoEngine → 四个 ORT session → PCM
              AvatarTextureRenderer（EGL 专用线程、Flutter Texture）
                TextureRegistry.SurfaceTexture → NativeAvatar JNI → Cubism Framework/Core → Hiyori
```

LLM 只负责文本，ASR 只负责转写，TTS 只负责合成，Cubism 只负责展示。音频播放位置决定 RMS 采样窗口，平滑后更新 `ParamMouthOpenY`。Hiyori 样例通过 `ParamMouthForm` 做简单微笑，点击触发 TapBody，不虚构不存在的表情资产。

## 所有权

Flutter 页面退出取消事件订阅并发送带 session 的 dispose。旧页面请求不会关闭新页面；原生事件同时带 session 与 request，只有仍有效的任务能发布事件。退出不会在主线程等待推理完成。

进程内只有一个推理执行器，串行执行 ASR、LLM、TTS。LLM 在每轮结束后释放，再建立 TTS sessions；TTS 在本轮结束释放。录音器、识别器、流、AudioTrack 都在 finally 中释放。队列线程在进程内复用，页面不创建新的线程池。

interrupt 增加取消代数，立即停录音/播放、设置 MNN 原子停止标记；模型释放排在当前任务之后，避免跨线程销毁正在执行的 native 对象。无法强行取消正在执行的单次 MNN prefill 或 ORT run，停止完成可能有延迟。页面关闭后不再通知 Flutter 状态。

Activity pause 停止推理和音频并暂停人物帧循环，但保留 EGL 与 Cubism 实例，避免麦克风权限弹窗等短暂切换导致人物重建；resume 接续绘制。离开数字人页面会暂停帧循环，Activity 销毁时由 GL 所属线程释放模型、EGL 和 Flutter 纹理。

## 状态与边界

初始化 → 就绪 → 聆听/生成/合成/播放 → idle。reply 只表示文本生成完成，idle 才表示本轮所有资源已释放。ASR final 在 idle 后才提交 LLM，避免同一队列出现 BUSY。

上下文最多保留三轮、模板化输入最多 768 tokens、回复最多 160 tokens；每段语音最多 48 字和 160 音频 frames，录音最长 30 秒，UI 最多 80 条消息。聊天历史只在内存中，不包含旧分支的长期 RAG 记忆。
