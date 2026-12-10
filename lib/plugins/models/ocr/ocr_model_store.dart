import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_paddle_ocr_v5/flutter_paddle_ocr_v5.dart';
import 'package:path_provider/path_provider.dart';

class OcrModelStore {
  static const _assets = <String, String>{
    'PP-OCRv6_tiny_det.onnx':
        '193bab7a04fca699a6c82e6abb5b81bdb28177f0abd4062552b04908dafb19f8',
    'PP-OCRv6_tiny_rec.onnx':
        '9ef676d6ed3c88256a2d92c640c44f25b0c40947e111b14b8be8f594091563e6',
    'ppocr_keys_v6_tiny_utf8.txt':
        'c5cbe34ef40c29c4df07ed012bf96569cb69a2d2a01a07027e9f13cb832bd9cd',
  };

  Future<ModelSource> prepare() async {
    final base = await getApplicationSupportDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}ocr_v6_tiny');
    await dir.create(recursive: true);
    final paths = <String, String>{};

    for (final entry in _assets.entries) {
      final name = entry.key;
      final target = File('${dir.path}${Platform.pathSeparator}$name');
      final bytes = await rootBundle.load('assets/models/ocr/$name');
      final data = bytes.buffer.asUint8List(
        bytes.offsetInBytes,
        bytes.lengthInBytes,
      );
      if (sha256.convert(data).toString() != entry.value) {
        throw StateError('Bundled OCR asset failed integrity check: $name');
      }

      if (!await target.exists() ||
          await target.length() != data.length ||
          sha256.convert(await target.readAsBytes()).toString() !=
              entry.value) {
        final temporary = File('${target.path}.tmp');
        await temporary.writeAsBytes(data, flush: true);
        if (await target.exists()) await target.delete();
        await temporary.rename(target.path);
      }
      paths[name] = target.path;
    }

    return ModelSource.filePaths(
      det: paths['PP-OCRv6_tiny_det.onnx']!,
      rec: paths['PP-OCRv6_tiny_rec.onnx']!,
      dict: paths['ppocr_keys_v6_tiny_utf8.txt']!,
    );
  }
}
