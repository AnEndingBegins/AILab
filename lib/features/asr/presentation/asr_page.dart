import 'package:onnx_mobile_demo/core/base/base_page.dart';
import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:record/record.dart';
import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'package:onnx_mobile_demo/plugins/models/asr/asr_model_store.dart';
import 'package:onnx_mobile_demo/services/local_memory_service.dart';
import 'package:onnx_mobile_demo/services/app_error_reporter.dart';

class AsrTestPage extends BasePage {
  const AsrTestPage({
    super.key,
    this.selectForAttraction = false,
    this.selectForConversation = false,
  });

  final bool selectForAttraction;
  final bool selectForConversation;

  @override
  BaseState<AsrTestPage> createState() => _AsrTestPageState();
}

class _AsrTestPageState extends BaseState<AsrTestPage> {
  final _recorder = AudioRecorder();
  sherpa.OnlineRecognizer? _recognizer;
  sherpa.OnlineStream? _stream;
  StreamSubscription<Uint8List>? _audioSubscription;
  String _status = '正在准备中文模型…';
  String _text = '';
  String? _error;
  String? _savedText;
  bool _savingMemory = false;
  bool _loading = true;
  bool _recording = false;
  bool _disposing = false;
  int _elapsedSeconds = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _prepare();
  }

  Future<void> _prepare() async {
    try {
      await sherpa.initBindingsAsync();
      final files = await AsrModelStore().prepare();
      final recognizer = sherpa.OnlineRecognizer(
        sherpa.OnlineRecognizerConfig(
          feat: const sherpa.FeatureConfig(sampleRate: 16000, featureDim: 80),
          model: sherpa.OnlineModelConfig(
            transducer: sherpa.OnlineTransducerModelConfig(
              encoder: files['encoder-epoch-99-avg-1.int8.onnx']!,
              decoder: files['decoder-epoch-99-avg-1.int8.onnx']!,
              joiner: files['joiner-epoch-99-avg-1.int8.onnx']!,
            ),
            tokens: files['tokens.txt']!,
            numThreads: 2,
            provider: 'cpu',
            debug: false,
            modelType: 'zipformer',
          ),
        ),
      );
      if (!mounted) {
        recognizer.free();
        return;
      }
      setState(() {
        _recognizer = recognizer;
        _loading = false;
        _status = '离线模型已就绪';
      });
    } catch (e, stack) {
      AppErrorReporter.report(e, stack);
      if (mounted) {
        setState(() {
          _loading = false;
          _status = '模型准备失败';
          _error = '$e';
        });
      }
    }
  }

  Future<void> _start() async {
    final recognizer = _recognizer;
    if (recognizer == null || _recording || _loading) return;
    try {
      if (!await _recorder.hasPermission()) {
        throw StateError('未获得麦克风权限');
      }
      final stream = recognizer.createStream();
      _stream = stream;
      final audio = await _recorder.startStream(
        const RecordConfig(
          encoder: AudioEncoder.pcm16bits,
          sampleRate: 16000,
          numChannels: 1,
          echoCancel: true,
          noiseSuppress: true,
        ),
      );
      _audioSubscription = audio.listen(
        (bytes) => _consumeAudio(bytes),
        onError: (Object error) {
          if (mounted) setState(() => _error = '麦克风读取失败：$error');
        },
      );
      setState(() {
        _recording = true;
        _status = '正在聆听…';
        _text = '';
        _savedText = null;
        _error = null;
        _elapsedSeconds = 0;
      });
      _timer = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() => _elapsedSeconds++);
      });
    } catch (e) {
      _stream?.free();
      _stream = null;
      if (mounted) setState(() => _error = '无法开始录音：$e');
    }
  }

  void _consumeAudio(Uint8List bytes) {
    if (_disposing) return;
    final recognizer = _recognizer;
    final stream = _stream;
    if (recognizer == null || stream == null || bytes.length < 2) return;
    final evenLength = bytes.length - (bytes.length.isOdd ? 1 : 0);
    final view = ByteData.sublistView(bytes, 0, evenLength);
    final samples = Float32List(evenLength ~/ 2);
    for (var i = 0; i < samples.length; i++) {
      samples[i] = view.getInt16(i * 2, Endian.little) / 32768.0;
    }
    stream.acceptWaveform(samples: samples, sampleRate: 16000);
    while (recognizer.isReady(stream)) {
      recognizer.decode(stream);
    }
    final partial = recognizer.getResult(stream).text;
    if (partial != _text && mounted) setState(() => _text = partial);
  }

  Future<void> _stop() async {
    if (!_recording) return;
    _timer?.cancel();
    _timer = null;
    try {
      await _recorder.stop();
      await _audioSubscription?.cancel();
      _audioSubscription = null;
      final recognizer = _recognizer;
      final stream = _stream;
      if (recognizer != null && stream != null) {
        stream.inputFinished();
        while (recognizer.isReady(stream)) {
          recognizer.decode(stream);
        }
        final finalText = recognizer.getResult(stream).text.trim();
        if (mounted) setState(() => _text = finalText);
        stream.free();
        _stream = null;
      }
      if (mounted) setState(() => _status = '识别完成');
    } catch (e) {
      if (mounted) setState(() => _error = '结束识别失败：$e');
    } finally {
      if (mounted) setState(() => _recording = false);
    }
  }

  Future<void> _saveToMemory() async {
    final text = _text.trim();
    if (text.isEmpty || _savingMemory || text == _savedText) return;
    setState(() => _savingMemory = true);
    try {
      await LocalMemoryService.instance.addMemory(text, source: '语音转写');
      if (!mounted) return;
      setState(() => _savedText = text);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('语音内容已保存到本机记忆。')));
    } catch (error) {
      if (mounted) {
        setState(() => _error = '保存到本地记忆失败：$error');
      }
    } finally {
      if (mounted) setState(() => _savingMemory = false);
    }
  }

  @override
  void dispose() {
    _disposing = true;
    _timer?.cancel();
    unawaited(_cleanup());
    super.dispose();
  }

  Future<void> _cleanup() async {
    try {
      if (_recording) await _recorder.stop();
    } catch (_) {
      // The recorder may already have stopped as the route was dismissed.
    }
    try {
      await _audioSubscription?.cancel();
    } catch (_) {
      // Continue releasing native resources even if stream cancellation fails.
    }
    _audioSubscription = null;
    try {
      await _recorder.dispose();
    } catch (_) {
      // Best-effort release during widget teardown.
    }
    _stream?.free();
    _stream = null;
    _recognizer?.free();
    _recognizer = null;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('离线语音识别')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 12, 20, 32),
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(22, 24, 22, 26),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color(0xFF171B36),
                    Color(0xFF29275F),
                    Color(0xFF4C40A0),
                  ],
                ),
              ),
              child: Column(
                children: [
                  Text(
                    _status,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    _loading ? '首次加载会准备离线模型' : '普通话 · 流式识别 · INT8',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: .72),
                      fontSize: 13,
                    ),
                  ),
                  const SizedBox(height: 22),
                  AnimatedContainer(
                    duration: const Duration(milliseconds: 240),
                    width: _recording ? 132 : 116,
                    height: _recording ? 132 : 116,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Colors.white.withValues(
                        alpha: _recording ? .18 : .10,
                      ),
                      border: Border.all(
                        color: const Color(0xFFB9B4FF).withValues(alpha: .7),
                        width: 1.5,
                      ),
                      boxShadow: _recording
                          ? [
                              BoxShadow(
                                color: const Color(
                                  0xFF9188FF,
                                ).withValues(alpha: .45),
                                blurRadius: 30,
                                spreadRadius: 4,
                              ),
                            ]
                          : const [],
                    ),
                    child: Icon(
                      _recording
                          ? Icons.graphic_eq_rounded
                          : Icons.mic_none_rounded,
                      size: 46,
                      color: const Color(0xFFE2DEFF),
                    ),
                  ),
                  const SizedBox(height: 14),
                  if (_recording)
                    Text(
                      '00:${_elapsedSeconds.toString().padLeft(2, '0')}',
                      style: const TextStyle(
                        color: Colors.white,
                        fontFeatures: [FontFeature.tabularFigures()],
                        fontSize: 14,
                      ),
                    ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton.icon(
                      onPressed: _loading
                          ? null
                          : (_recording ? _stop : _start),
                      style: FilledButton.styleFrom(
                        backgroundColor: const Color(0xFFE9E7FF),
                        foregroundColor: const Color(0xFF302A7C),
                      ),
                      icon: Icon(
                        _recording
                            ? Icons.stop_circle_outlined
                            : Icons.mic_rounded,
                      ),
                      label: Text(
                        _loading ? '模型准备中…' : (_recording ? '结束并保留文字' : '开始说话'),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 22),
            Row(
              children: [
                Text(
                  '识别结果',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                if (_text.isNotEmpty)
                  TextButton.icon(
                    onPressed: () => setState(() => _text = ''),
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    label: const Text('清空'),
                  ),
              ],
            ),
            Container(
              constraints: const BoxConstraints(minHeight: 150),
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: const Color(0xFFE5E8EC)),
              ),
              child: Text(
                _text.isEmpty ? '识别出的文字会显示在这里。点击上方按钮并说一句中文试试。' : _text,
                style: TextStyle(
                  fontSize: 17,
                  height: 1.55,
                  color: _text.isEmpty
                      ? const Color(0xFF8A939E)
                      : const Color(0xFF1B2430),
                ),
              ),
            ),
            if (_text.trim().isNotEmpty && !_recording) ...[
              const SizedBox(height: 10),
              if (widget.selectForAttraction)
                Align(
                  alignment: Alignment.centerLeft,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.of(context).pop(_text.trim()),
                    icon: const Icon(Icons.travel_explore_rounded),
                    label: const Text('用这句话查询景点'),
                  ),
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: widget.selectForConversation
                    ? FilledButton.icon(
                        onPressed: () =>
                            Navigator.of(context).pop(_text.trim()),
                        icon: const Icon(Icons.send_rounded),
                        label: const Text('发送到对话'),
                      )
                    : FilledButton.tonalIcon(
                        onPressed: _savingMemory || _text.trim() == _savedText
                            ? null
                            : _saveToMemory,
                        icon: Icon(
                          _text.trim() == _savedText
                              ? Icons.check_circle_outline_rounded
                              : Icons.bookmark_add_outlined,
                        ),
                        label: Text(
                          _savingMemory
                              ? '正在保存…'
                              : (_text.trim() == _savedText
                                    ? '已保存到本地记忆'
                                    : '保存到本地记忆'),
                        ),
                      ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
              if (!_loading && _recognizer == null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _prepare,
                    icon: const Icon(Icons.refresh),
                    label: const Text('重新加载模型'),
                  ),
                ),
            ],
            const SizedBox(height: 16),
            const Row(
              children: [
                Icon(
                  Icons.lock_outline_rounded,
                  size: 16,
                  color: Color(0xFF7B8490),
                ),
                SizedBox(width: 7),
                Expanded(
                  child: Text(
                    '语音在设备本地识别，不会上传到服务器。',
                    style: TextStyle(fontSize: 12, color: Color(0xFF737D89)),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
