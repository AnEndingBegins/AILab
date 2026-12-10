import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'bundled OCR models and UTF-8 dictionary match the pinned release',
    () async {
      const assets = <String, String>{
        'PP-OCRv6_tiny_det.onnx':
            '193bab7a04fca699a6c82e6abb5b81bdb28177f0abd4062552b04908dafb19f8',
        'PP-OCRv6_tiny_rec.onnx':
            '9ef676d6ed3c88256a2d92c640c44f25b0c40947e111b14b8be8f594091563e6',
        'ppocr_keys_v6_tiny_utf8.txt':
            'c5cbe34ef40c29c4df07ed012bf96569cb69a2d2a01a07027e9f13cb832bd9cd',
      };
      for (final asset in assets.entries) {
        final bytes = await rootBundle.load('assets/models/ocr/${asset.key}');
        final data = bytes.buffer.asUint8List(
          bytes.offsetInBytes,
          bytes.lengthInBytes,
        );
        expect(sha256.convert(data).toString(), asset.value);
      }
    },
  );
}
