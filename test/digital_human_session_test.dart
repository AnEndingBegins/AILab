import 'dart:async';
import 'package:flutter_test/flutter_test.dart';
import 'package:onnx_mobile_demo/features/digital_human/viewmodel/digital_human_view_model.dart';
import 'package:onnx_mobile_demo/plugins/models/digital_human/native_bridge.dart';

class FakeBridge extends NativeDigitalHumanBridge {
  Completer<bool>? microphonePermission;
  int recordings = 0;
  final controller = StreamController<Map<String, dynamic>>.broadcast(
    sync: true,
  );
  int sends = 0;
  bool disposed = false;
  @override
  Stream<Map<String, dynamic>> get events => controller.stream;
  @override
  Future<Map<String, dynamic>> initialize(String session) async => {
    'llm': true,
    'asr': true,
    'tts': true,
  };
  @override
  Future<int?> generate(String session, String prompt, bool speech) async {
    sends++;
    return sends;
  }

  @override
  Future<void> interrupt(String session) async {}
  @override
  Future<bool> requestMicrophone() async =>
      microphonePermission == null ? true : await microphonePermission!.future;
  @override
  Future<int?> startAsr(String session) async => ++recordings;
  @override
  Future<void> dispose(String session) async {
    disposed = true;
  }

  void emit(String session, String type, [String text = '']) =>
      controller.add({'session': session, 'type': type, 'text': text});
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'background cancellation releases busy without sending transcript',
    () async {
      final bridge = FakeBridge();
      final vm = DigitalHumanViewModel(bridge: bridge);
      await Future<void>.delayed(Duration.zero);
      await vm.microphone();
      bridge.controller.add({
        'session': vm.session,
        'request': 1,
        'type': 'asrFinal',
        'text': '取消录音',
      });
      bridge.controller.add({
        'session': vm.session,
        'request': 1,
        'type': 'idle',
        'cancelled': true,
      });
      expect(vm.busy, isFalse);
      expect(vm.listening, isFalse);
      expect(bridge.sends, 0);
      vm.dispose();
      await bridge.controller.close();
    },
  );
  test(
    'permission result cannot restart recording after interruption',
    () async {
      final bridge = FakeBridge()..microphonePermission = Completer<bool>();
      final vm = DigitalHumanViewModel(bridge: bridge);
      await Future<void>.delayed(Duration.zero);
      final pending = vm.microphone();
      await vm.interrupt();
      bridge.microphonePermission!.complete(true);
      await pending;
      expect(bridge.recordings, 0);
      expect(vm.busy, isFalse);
      vm.dispose();
      await bridge.controller.close();
    },
  );
  test(
    'reply remains busy until speech has ended; stale session is ignored',
    () async {
      final bridge = FakeBridge();
      final vm = DigitalHumanViewModel(bridge: bridge);
      await Future<void>.delayed(Duration.zero);
      expect(vm.ready, isTrue);
      await vm.send('你好');
      bridge.emit('old-page', 'reply', '过期回复');
      expect(vm.messages.length, 1);
      bridge.emit(vm.session, 'reply', '你好');
      expect(vm.busy, isTrue);
      expect(vm.messages.last.text, '你好');
      bridge.emit(vm.session, 'idle');
      expect(vm.busy, isFalse);
      vm.dispose();
      expect(bridge.disposed, isTrue);
      bridge.emit(vm.session, 'reply', 'late');
      expect(vm.messages.length, 2);
      await bridge.controller.close();
    },
  );
  test(
    'ASR final queues text only after recognizer release, interruption drops transcript',
    () async {
      final bridge = FakeBridge();
      final vm = DigitalHumanViewModel(bridge: bridge);
      await Future<void>.delayed(Duration.zero);
      bridge.emit(vm.session, 'asrFinal', '今天天气怎么样');
      expect(bridge.sends, 0);
      bridge.emit(vm.session, 'idle');
      expect(bridge.sends, 1);
      bridge.emit(vm.session, 'asrFinal', '不应该发送');
      await vm.interrupt();
      bridge.emit(vm.session, 'idle');
      expect(bridge.sends, 1);
      vm.dispose();
      await bridge.controller.close();
    },
  );
  test(
    'late idle from an interrupted request cannot unlock a new reply',
    () async {
      final bridge = FakeBridge();
      final vm = DigitalHumanViewModel(bridge: bridge);
      await Future<void>.delayed(Duration.zero);
      await vm.send('第一句');
      await vm.interrupt();
      await vm.send('第二句');
      bridge.controller.add({
        'session': vm.session,
        'request': 1,
        'type': 'idle',
      });
      expect(vm.busy, isTrue);
      bridge.controller.add({
        'session': vm.session,
        'request': 2,
        'type': 'idle',
      });
      expect(vm.busy, isFalse);
      vm.dispose();
      await bridge.controller.close();
    },
  );
}
