# Offline attraction query demo

## Imported official dataset

- Source: **浙江省3A级以上旅游景区信息**, from 温州市公共数据开放平台; source agency: 温州市文化广电旅游局.
- Dataset page: https://data.wenzhou.gov.cn/jdop_front/detail/data.do?iid=17380
- License agreement shown by the platform: https://data.wenzhou.gov.cn/jdop_front/channal/kfxy.do?type=json&id=17380
- The catalog page marks the dataset fully open with no extra access condition. The platform agreement permits free copying, publishing, reuse, and sharing, and requires attribution to 温州市公共数据开放平台 plus download date. Apps must tell users the data remains subject to the platform agreement and obtain downstream user acknowledgment.
- The source page says last updated 2026-05-28, update cycle “不更新”, and 66 source rows. Ten rows carry a deleted flag, so 56 active records were imported. Their coordinates and addresses show that the usable records cover 温州市, not all of Zhejiang Province.
- The app stores the official attraction name, grade, type, address, description, and coordinates. Public phone fields were omitted. The app derives 亲子/自然/历史 tags from official type, names, and description; these derived tags are not official classifications.
- Platform terms state that the data may be incomplete, inaccurate, or stale. The app therefore displays the source and dates and does not label the content as real-time.

## Included assets

- `assets/models/attractions/attraction_intent.onnx`: five-class Chinese intent model (`region`, `category`, `nearby`, `detail`, `general`).
- `assets/models/attractions/vocab.json`: character 1–3 gram feature dictionary used by the Flutter preprocessor.
- `assets/data/attractions.sqlite`: bundled database copied into the app's SQLite data directory on first launch.
- `assets/data/regions.json`: province, city, and district names represented in this catalog.
- `assets/data/source_metadata.json`: provenance, dates, scope, and terms.
- `ml/source_data/zhejiang_a3_plus_snapshot_2026-12-10.json`: selected non-contact fields from the downloaded public dataset export.
- `ml/training_samples.jsonl`: Chinese utterance examples used to train the intent classifier.

## Retrain and rebuild

With Python 3.10 or newer:

```powershell
python -m pip install -r ml/requirements.txt
python ml/build_database.py
python ml/train_intent.py
dart run ml/verify_runtime.dart
```

`train_intent.py` writes the JSONL corpus, vector dictionary, labels, and ONNX model, then validates the exported model with ONNX Runtime. `verify_runtime.dart` independently loads the model through the Flutter/Dart ONNX executor and checks representative queries.

To refresh the data, obtain a new export from the cited open-data record, verify its current license and update metadata, replace the snapshot, and rebuild the SQLite seed. The source record currently says its update cycle is “不更新”, so new records should not be assumed to arrive automatically. Increment the bundled database filename in `lib/services/attraction_service.dart` when shipping a changed seed so existing installations copy the new database.

## 安徽景区数据

The bundled SQLite seed now includes 13 official Anhui National 5A scenic-area records, sourced from the Ministry of Culture and Tourism's Anhui province listing and checked on 2026-12-10. The page lists a data cutoff of 2025-03-11 and does not provide coordinates. It is a list of Anhui 5A attractions, not a complete Anhui attraction catalog; location-nearby ranking skips entries without coordinates. The page does not state a separate open-data license, so the app displays a source and reuse notice and uses only factual name, grade, and location fields. See `ml/source_data/anhui_5a_snapshot_2026-12-10.json`.

The database builder merges this with the Wenzhou open-data snapshot. Its generated database schema allows unknown coordinates, and `attractions_v3.sqlite` is used so existing installations copy the updated seed.

## 本地语义记忆

The home page has a local-memory feature. Users can add a note, or save a finalized ASR transcript with an explicit button. A quantized BGE small Chinese ONNX model creates normalized 512-dimensional vectors on device; text, source, timestamp, and vectors are stored in `local_memory.sqlite` under the app database directory. Search ranks stored chunks by cosine similarity. The database is not bundled or synchronized, so saved memory remains after process/app restart but is removed if the app is uninstalled or its data is cleared.
