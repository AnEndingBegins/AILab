import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';

class AsrModelStore {
  static const _assets = <String>[
    'encoder-epoch-99-avg-1.int8.onnx',
    'decoder-epoch-99-avg-1.int8.onnx',
    'joiner-epoch-99-avg-1.int8.onnx',
    'tokens.txt',
  ];

  Future<Map<String, String>> prepare() async {
    final support = await getApplicationSupportDirectory();
    final modelDir = Directory(
      '${support.path}${Platform.pathSeparator}asr_zh_14m',
    );
    await modelDir.create(recursive: true);
    final paths = <String, String>{};
    for (final name in _assets) {
      final target = File('${modelDir.path}${Platform.pathSeparator}$name');
      final bytes = await rootBundle.load('assets/models/asr/$name');
      final data = bytes.buffer.asUint8List(
        bytes.offsetInBytes,
        bytes.lengthInBytes,
      );
      if (!await target.exists() || await target.length() != data.length) {
        final temporary = File('${target.path}.tmp');
        await temporary.writeAsBytes(data, flush: true);
        if (await target.exists()) await target.delete();
        await temporary.rename(target.path);
      }
      paths[name] = target.path;
    }
    return paths;
  }
}
