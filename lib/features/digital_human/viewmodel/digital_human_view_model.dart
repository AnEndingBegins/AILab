import 'dart:async';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../core/base/base_view_model.dart';
import '../../../plugins/models/digital_human/native_bridge.dart';

final digitalHumanProvider = ChangeNotifierProvider.autoDispose(
  (ref) => DigitalHumanViewModel(),
);
typedef ChatMessage = ({bool user, String text});

class DigitalHumanViewModel extends BaseViewModel {
  DigitalHumanViewModel({NativeDigitalHumanBridge? bridge})
    : bridge = bridge ?? const NativeDigitalHumanBridge() {
    _events = this.bridge.events.listen(_event, onError: _error);
    unawaited(initialize());
  }
  final NativeDigitalHumanBridge bridge;
  static int _counter = 0;
  final session = '${DateTime.now().microsecondsSinceEpoch}-${++_counter}';
  late final StreamSubscription<Map<String, dynamic>> _events;
  final List<ChatMessage> _messages = [];
  List<ChatMessage> get messages => List.unmodifiable(_messages);
  Map<String, dynamic> capabilities = {};
  String status = '正在校验本地模型';
  String partial = '';
  String _transcript = '';
  bool ready = false;
  bool busy = true;
  bool listening = false;
  bool speech = true;
  bool smile = false;
  bool _closed = false;
  bool _stopping = false;
  bool _failed = false;
  bool get failed => _failed;
  int _initialization = 0;
  int _operation = 0;
  int? _activeRequest;
  bool _accepting = false;
  final _pendingEvents = <Map<String, dynamic>>[];
  void _publish() {
    if (!_closed) notifyListeners();
  }

  void _error(Object error) {
    if (_closed) return;
    _failed = true;
    status = error is PlatformException
        ? (error.message ?? error.code)
        : error.toString();
    _publish();
  }

  Future<void> initialize() async {
    final attempt = ++_initialization;
    _failed = false;
    ready = false;
    busy = true;
    status = '正在校验本地模型';
    _publish();
    try {
      final result = await bridge.initialize(session);
      if (_closed || attempt != _initialization) return;
      capabilities = result;
      ready = result['llm'] == true;
      status = ready ? '离线对话已就绪' : '未找到 Pocket 模型';
    } catch (error) {
      if (!_closed && attempt == _initialization) _error(error);
    } finally {
      if (!_closed && attempt == _initialization) {
        busy = false;
        _publish();
      }
    }
  }

  void _event(Map<String, dynamic> event) {
    if (_closed || _stopping || event['session'] != session) return;
    if (_accepting) {
      _pendingEvents.add(event);
      return;
    }
    if (event['type'] != 'avatarError' &&
        event['request'] is int &&
        _activeRequest != event['request']) {
      return;
    }
    switch (event['type']) {
      case 'partial':
        partial = '${event['text'] ?? ''}';
      case 'reply':
        partial = '';
        _append(false, '${event['text'] ?? ''}');
      case 'asrPartial':
        partial = '${event['text'] ?? ''}';
      case 'asrFinal':
        _transcript = '${event['text'] ?? ''}'.trim();
        partial = '';
      case 'state':
        status = '${event['message'] ?? ''}';
      case 'error':
        _failed = true;
        status = '${event['message'] ?? '推理失败'}';
      case 'avatarError':
        capabilities = {...capabilities, 'live2d': false};
        status = '数字人加载失败：${event['message']}';
      case 'idle':
        busy = false;
        listening = false;
        if (event['cancelled'] == true) {
          _transcript = '';
          partial = '';
        }
        final transcript = _transcript;
        _transcript = '';
        if (!_stopping && transcript.isNotEmpty) {
          unawaited(send(transcript));
        } else if (!_stopping && !_failed) {
          status = '离线对话已就绪';
        }
    }
    _publish();
  }

  void _accepted(int? request) {
    _activeRequest = request;
    _accepting = false;
    final events = List<Map<String, dynamic>>.of(_pendingEvents);
    _pendingEvents.clear();
    for (final event in events) {
      _event(event);
    }
  }

  void _append(bool user, String text) {
    _messages.add((user: user, text: text));
    if (_messages.length > 80) _messages.removeRange(0, _messages.length - 80);
  }

  Future<void> send(String text) async {
    text = text.trim();
    if (_closed || !ready || busy || text.isEmpty) return;
    busy = true;
    _failed = false;
    partial = '';
    status = '正在思考';
    _append(true, text);
    _publish();
    _accepting = true;
    final operation = ++_operation;
    try {
      final request = await bridge.generate(session, text, speech);
      if (!_closed && !_stopping && operation == _operation) _accepted(request);
    } catch (error) {
      if (_closed || operation != _operation) return;
      _accepting = false;
      _pendingEvents.clear();
      if (!_closed) {
        busy = false;
        _error(error);
      }
    }
  }

  Future<void> microphone() async {
    if (listening) {
      await bridge.stopAsr(session);
      return;
    }
    if (_closed || busy || !ready || capabilities['asr'] != true) return;
    _failed = false;
    busy = true;
    _publish();
    final operation = ++_operation;
    try {
      final allowed = await bridge.requestMicrophone();
      if (_closed || operation != _operation) return;
      if (!allowed) {
        busy = false;
        status = '需要麦克风权限';
        _publish();
        return;
      }
      listening = true;
      status = '正在聆听';
      _publish();
      _accepting = true;
      final request = await bridge.startAsr(session);
      if (!_closed && !_stopping && operation == _operation) _accepted(request);
    } catch (error) {
      if (_closed || operation != _operation) return;
      _accepting = false;
      _pendingEvents.clear();
      if (!_closed) {
        busy = false;
        listening = false;
        _error(error);
      }
    }
  }

  Future<void> interrupt() async {
    if (_closed || _stopping) return;
    _stopping = true;
    ++_operation;
    _activeRequest = null;
    _accepting = false;
    _pendingEvents.clear();
    _transcript = '';
    ++_initialization;
    status = '正在停止';
    _publish();
    try {
      await bridge.interrupt(session);
    } catch (error) {
      _error(error);
    } finally {
      if (!_closed) {
        busy = false;
        listening = false;
        partial = '';
        status = '已停止';
        _stopping = false;
        _publish();
      }
    }
  }

  void toggleSpeech() {
    speech = !speech;
    _publish();
  }

  Future<void> toggleSmile() async {
    smile = !smile;
    try {
      await bridge.expression(smile ? 'smile' : 'neutral');
    } catch (error) {
      _error(error);
    }
    _publish();
  }

  @override
  void dispose() {
    _closed = true;
    ++_operation;
    unawaited(_events.cancel());
    unawaited(bridge.dispose(session).catchError((Object _) {}));
    super.dispose();
  }
}
