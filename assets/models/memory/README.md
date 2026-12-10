# 本地记忆 Embedding 模型

- Base model: `BAAI/bge-small-zh-v1.5` (MIT), a Chinese sentence embedding model.
- ONNX conversion and dynamic INT8 weights: `Xenova/bge-small-zh-v1.5`, `onnx/model_quantized.onnx`.
- Model size: 24,010,842 bytes; output: 512 dimensions; BERT CLS pooling followed by L2 normalization.
- `tokenizer.json` is the Hugging Face WordPiece tokenizer used by `onnx_runtime_dart`.
- Local-memory text and float32 vectors are stored in the app's `local_memory.sqlite`, separate from the bundled attraction database. ASR output is stored only after the user taps “保存到本地记忆”.
- The search query uses the BGE retrieval instruction prefix; each saved text is embedded locally. SQLite persists both content and vectors between app launches. Removing the app or clearing app data deletes this memory.
- ONNX model repository: https://huggingface.co/Xenova/bge-small-zh-v1.5
- Base model card: https://huggingface.co/BAAI/bge-small-zh-v1.5
