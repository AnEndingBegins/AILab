import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('fixed input native speech timing', (tester) async {
    const channel = MethodChannel('ailab_mnn/native');
    for (var i = 0; i < 60; i++) {
      try {
        final caps = await channel.invokeMapMethod<String, dynamic>(
          'initialize',
          {'session': 'speech-probe'},
        );
        if (caps?['tts'] == true && caps?['asr'] == true) break;
      } on PlatformException {
        // A fresh integration install needs host-side model provisioning.
      }
      await Future<void>.delayed(const Duration(seconds: 2));
    }
    for (final sample in [
      (text: '你好。', voice: 'Xiaoyu'),
      (text: '你好，我是你的离线助手。', voice: 'Xiaoyu'),
      (text: '你好！有什么我可以帮你的吗？', voice: 'Xiaoyu'),
      (text: '今天天气怎么样？', voice: 'Xiaoyu'),
      (text: '我可以陪你聊天，也可以帮你安排明天的计划。', voice: 'Xiaoyu'),
    ]) {
      final metrics = await channel.invokeMapMethod<String, dynamic>(
        'benchmarkSpeech',
        {'text': sample.text, 'voice': sample.voice},
      );
      expect(metrics?['frames'], greaterThan(0));
      final limit = (sample.text.runes.length * 4).clamp(24, 160);
      expect(
        metrics?['frames'],
        lessThan(limit),
        reason: 'Must reach natural EOS',
      );
      if (sample.text == '你好。') {
        expect('${metrics?['transcript']}'.replaceAll(RegExp(r'\s'), ''), '你好');
      }
      // ignore: avoid_print
      print('SPEECH_METRICS: $sample $metrics');
    }
  });
}
