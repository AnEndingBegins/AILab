import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:onnx_mobile_demo/main.dart';
import 'package:onnx_mobile_demo/services/chat_model_service.dart';
import 'package:onnx_mobile_demo/services/local_memory_service.dart';

// Optional USB proxy for this test only; the installed app keeps its normal network.
class _TestProxy extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) {
    return super.createHttpClient(context)
      ..findProxy = (_) =>
          'PROXY ${const String.fromEnvironment('TEST_MODEL_PROXY')}';
  }
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'download, load, recall old turns and leave during generation',
    (tester) async {
      if (const String.fromEnvironment('TEST_MODEL_PROXY').isNotEmpty) {
        HttpOverrides.global = _TestProxy();
      }
      final model = ChatModelService.instance;
      final memory = LocalMemoryService.instance;
      await tester.runAsync(() async {
        await model.prepare();
        var lastPercent = -1;
        void progress() {
          final percent = (model.progress * 100).floor();
          if (percent ~/ 10 != lastPercent ~/ 10 ||
              model.status != ChatModelStatus.downloading) {
            debugPrint(
              'CHAT_TEST model=${model.status.name} progress=$percent error=${model.error}',
            );
            lastPercent = percent;
          }
        }

        model.addListener(progress);
        await model.downloadAndLoad().timeout(const Duration(minutes: 8));
        model.removeListener(progress);
        expect(model.isReady, isTrue, reason: model.error);
        await memory.initialize();
      });
      await tester.pumpWidget(const DemoApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('端侧对话与记忆'));
      await tester.pumpAndSettle();

      Future<void> submitMessage(String text) async {
        await tester.enterText(find.byType(TextField), text);
        FocusManager.instance.primaryFocus?.unfocus();
        await tester.pumpAndSettle();
        final send = tester.widget<IconButton>(
          find
              .ancestor(
                of: find.byTooltip('发送消息'),
                matching: find.byType(IconButton),
              )
              .first,
        );
        expect(send.onPressed, isNotNull);
        send.onPressed!();
        await tester.pump();
      }

      Future<void> waitForReply() async {
        final deadline = DateTime.now().add(const Duration(minutes: 3));
        while (DateTime.now().isBefore(deadline)) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 300)),
          );
          await tester.pump();
          final send = tester.widget<IconButton>(
            find
                .ancestor(
                  of: find.byTooltip('发送消息'),
                  matching: find.byType(IconButton),
                )
                .first,
          );
          if (send.onPressed != null) return;
        }
        fail('Reply timed out');
      }

      await submitMessage('当前天气怎么样？');
      await waitForReply();
      expect(find.textContaining('对话处理失败'), findsNothing);
      await tester.runAsync(() async {
        final turns = await memory.recentConversationMessages(limit: 2);
        expect(turns.last.role, 'assistant');
        expect(turns.last.text, isNotEmpty);
        debugPrint('CHAT_TEST weather_reply=${turns.last.text}');
        for (var i = 0; i < 12; i++) {
          final text = '测试插话第${i + 1}句：我喜欢周末在公园散步。';
          await memory.addMemory(text, source: '对话');
          await memory.addConversationMessage(role: 'user', text: text);
          await memory.addConversationMessage(role: 'assistant', text: '已经记下。');
        }
      });
      await submitMessage('我之前问过天气怎么样么？');
      await waitForReply();
      expect(find.textContaining('对话处理失败'), findsNothing);
      await tester.runAsync(() async {
        final turns = await memory.recentConversationMessages(limit: 2);
        expect(turns.last.role, 'assistant');
        debugPrint('CHAT_TEST recall_reply=${turns.last.text}');
        final matches = await memory.search('天气怎么样', limit: 20);
        expect(
          matches.any((item) => item.text == '当前天气怎么样？'),
          isTrue,
          reason: '旧天气问题应能从 SQLite/BGE 记忆中检索到',
        );
        debugPrint('CHAT_TEST persisted_weather_retrieval=PASS');
      });
      await submitMessage('请介绍安徽的自然风景。');
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 2)),
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(seconds: 3)),
      );
      await tester.pump();
      await tester.tap(find.text('端侧对话与记忆'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      debugPrint('CHAT_TEST leave_and_return=PASS');
      HttpOverrides.global = null;
    },
    timeout: const Timeout(Duration(minutes: 15)),
  );
}
