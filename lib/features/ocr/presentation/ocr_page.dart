import 'package:onnx_mobile_demo/core/base/base_page.dart';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_paddle_ocr_v5/flutter_paddle_ocr_v5.dart';
import 'package:image_picker/image_picker.dart';

import 'package:onnx_mobile_demo/plugins/models/ocr/ocr_model_store.dart';
import 'package:onnx_mobile_demo/ocr_reading_order.dart';

class OcrPage extends BasePage {
  const OcrPage({super.key});

  @override
  BaseState<OcrPage> createState() => _OcrPageState();
}

class _OcrPageState extends BaseState<OcrPage> {
  final _picker = ImagePicker();
  PaddleOcr? _ocr;
  Uint8List? _imageBytes;
  ui.Image? _decodedImage;
  List<OcrResult> _results = const [];
  String? _error;
  int? _elapsedMs;
  bool _loading = true;
  bool _running = false;
  bool _hasRecognized = false;

  @override
  void initState() {
    super.initState();
    _loadModels();
    _recoverLostImage();
  }

  Future<void> _loadModels() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final source = await OcrModelStore().prepare();
      final ocr = await PaddleOcr.create(
        source: source,
        cpuThreadNum: 4,
        useDilation: true,
        detDbThresh: 0.2,
        detDbBoxThresh: 0.4,
        detDbUnclipRatio: 1.4,
      );
      if (!mounted) {
        await ocr.dispose();
        return;
      }
      setState(() {
        _ocr = ocr;
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _error = '模型初始化失败：$e';
          _loading = false;
        });
      }
    }
  }

  Future<void> _recoverLostImage() async {
    try {
      final response = await _picker.retrieveLostData();
      if (response.isEmpty || !mounted) return;
      if (response.exception != null) {
        setState(() => _error = '恢复照片失败：${response.exception}');
      } else if (response.files case final files? when files.isNotEmpty) {
        await _recognize(files.first);
      }
    } catch (e) {
      if (mounted) setState(() => _error = '恢复照片失败：$e');
    }
  }

  Future<void> _pick(ImageSource source) async {
    if (_running || _loading) return;
    try {
      final file = await _picker.pickImage(
        source: source,
        maxWidth: 2000,
        maxHeight: 2000,
        imageQuality: 90,
        requestFullMetadata: false,
      );
      if (file != null && mounted) await _recognize(file);
    } catch (e) {
      if (mounted) setState(() => _error = '读取图片失败：$e');
    }
  }

  Future<void> _recognize(XFile file) async {
    if (_running) return;
    setState(() {
      _running = true;
      _error = null;
      _results = const [];
      _hasRecognized = false;
      _elapsedMs = null;
    });
    try {
      final bytes = await file.readAsBytes();
      final decoded = await decodeImageFromList(bytes);
      if (!mounted) {
        decoded.dispose();
        return;
      }
      final oldImage = _decodedImage;
      setState(() {
        _imageBytes = bytes;
        _decodedImage = decoded;
      });
      oldImage?.dispose();

      // Recovery can race with initialization after an Android activity restart.
      while (_loading && mounted) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      final ocr = _ocr;
      if (ocr == null) throw StateError('OCR 模型不可用，请重试加载');
      final timer = Stopwatch()..start();
      final results = await ocr.recognize(
        bytes,
        maxSideLen: 960,
        runDetection: true,
        runClassification: false,
        runRecognition: true,
      );
      timer.stop();
      if (mounted) {
        setState(() {
          _results = sortOcrResultsInReadingOrder(
            results.where((item) => item.text.trim().isNotEmpty).toList(),
          );
          _elapsedMs = timer.elapsedMilliseconds;
          _hasRecognized = true;
        });
      }
    } catch (e) {
      if (mounted) setState(() => _error = '识别失败：$e');
    } finally {
      if (mounted) setState(() => _running = false);
    }
  }

  Future<void> _copyText() async {
    await Clipboard.setData(
      ClipboardData(text: _results.map((item) => item.text).join('\n')),
    );
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('已复制识别文字')));
    }
  }

  @override
  void dispose() {
    _ocr?.dispose();
    _decodedImage?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final ready = !_loading && !_running && _ocr != null;
    final image = _decodedImage;
    return Scaffold(
      appBar: AppBar(title: const Text('本地文字识别')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          children: [
            if (_loading) const LinearProgressIndicator(),
            Text(
              _loading
                  ? '正在准备模型…'
                  : _running
                  ? '正在识别…'
                  : '选择图片开始识别',
              style: theme.textTheme.titleMedium,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: ready ? () => _pick(ImageSource.gallery) : null,
                    icon: const Icon(Icons.photo_library_outlined),
                    label: const Text('相册选图'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: ready ? () => _pick(ImageSource.camera) : null,
                    icon: const Icon(Icons.camera_alt_outlined),
                    label: const Text('拍照识别'),
                  ),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              if (_ocr == null && !_loading)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _loadModels,
                    icon: const Icon(Icons.refresh),
                    label: const Text('重新加载模型'),
                  ),
                ),
            ],
            if (_running) ...[
              const SizedBox(height: 12),
              const LinearProgressIndicator(),
            ],
            if (_imageBytes != null && image != null) ...[
              const SizedBox(height: 20),
              LayoutBuilder(
                builder: (context, constraints) {
                  final scale = constraints.maxWidth / image.width;
                  final height = (image.height * scale).clamp(1.0, 420.0);
                  final width = image.width * height / image.height;
                  return Center(
                    child: SizedBox(
                      width: width,
                      height: height,
                      child: InteractiveViewer(
                        minScale: 1,
                        maxScale: 4,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Image.memory(_imageBytes!, fit: BoxFit.fill),
                            CustomPaint(
                              painter: _BoxesPainter(
                                _results,
                                image.width.toDouble(),
                                image.height.toDouble(),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ],
            if (_hasRecognized) ...[
              const SizedBox(height: 22),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      '识别结果 · ${_results.length} 处 · $_elapsedMs ms',
                      style: theme.textTheme.titleMedium,
                    ),
                  ),
                  IconButton(
                    onPressed: _results.isEmpty ? null : _copyText,
                    icon: const Icon(Icons.copy_outlined),
                    tooltip: '复制全部文字',
                  ),
                ],
              ),
              if (_results.isEmpty)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 20),
                  child: Text('未检测到文字，可尝试拍摄更清晰的图片。'),
                ),
              for (final (index, result) in _results.indexed)
                Column(
                  children: [
                    if (index > 0) const Divider(height: 1),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: SelectableText(result.text),
                      subtitle: Text(
                        '置信度 ${(result.confidence * 100).toStringAsFixed(0)}%',
                      ),
                    ),
                  ],
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BoxesPainter extends CustomPainter {
  const _BoxesPainter(this.results, this.imageWidth, this.imageHeight);

  final List<OcrResult> results;
  final double imageWidth;
  final double imageHeight;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFF08BCA5)
      ..strokeWidth = 2
      ..style = PaintingStyle.stroke;
    for (final result in results) {
      if (result.points.length < 3) continue;
      final path = Path();
      for (final (index, point) in result.points.indexed) {
        final p = Offset(
          point.dx / imageWidth * size.width,
          point.dy / imageHeight * size.height,
        );
        if (index == 0) {
          path.moveTo(p.dx, p.dy);
        } else {
          path.lineTo(p.dx, p.dy);
        }
      }
      canvas.drawPath(path..close(), paint);
    }
  }

  @override
  bool shouldRepaint(covariant _BoxesPainter oldDelegate) =>
      oldDelegate.results != results ||
      oldDelegate.imageWidth != imageWidth ||
      oldDelegate.imageHeight != imageHeight;
}
