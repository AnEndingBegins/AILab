# MNN-Pocket model (do not commit weights)

Copy the official `MNN-Pocket-0.3B-MNN` repository contents into this directory at runtime or package them via a separately licensed asset channel. Expected files include `config.json`, `llm_config.json`, `llm.mnn`, `llm.mnn.weight`, and `tokenizer.mtok`. The official INT4 package reports ~173 MB. Keep weights out of Git and install them under app-private storage before native initialization.
