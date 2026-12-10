# 应用结构（MVVM）

```text
lib/
  app/                         应用入口、全局主题与 go_router 导航
  core/                        BasePage/BaseState/BaseViewModel、工具类与通用组件
  features/<功能>/
    data/                      数据源、Repository 实现
    domain/                    功能模型与 Repository 契约
    viewmodel/                 页面状态与用户操作
    presentation/              Flutter 页面与组件
  plugins/models/               ASR、OCR、景点、记忆、聊天模型插件边界
  services/                    SQLite、ONNX、ASR、OCR、GGUF 等基础设施
```

应用使用 Riverpod ProviderScope 和 `go_router` 集中管理依赖与导航。首页、景点查询和本地记忆已有 ViewModel；景点与记忆通过 Repository 隔离服务访问。ASR、OCR、对话页面已按功能归入 `features/<功能>/presentation/`，并由 go_router 暴露独立路由。ASR/OCR 模型存储实现位于 `plugins/models/<模型>/`；景点、记忆和聊天插件提供服务导出边界。录音流、原生 OCR 实例和对话长任务当前仍由各自页面协调，后续可迁入专属 ViewModel，同时保持原有资源释放和取消语义。原生模型资产路径保持不变。

新增功能时按 `presentation → viewmodel → domain/repository → data/services` 依赖方向组织，ViewModel 不依赖 Widget；页面只负责显示状态、收集输入和转发操作。模型仍由用户进入对应功能时按需初始化，应用启动不加载大型模型。
