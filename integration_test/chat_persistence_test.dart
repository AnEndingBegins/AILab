import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:onnx_mobile_demo/main.dart';
import 'package:onnx_mobile_demo/services/chat_model_service.dart';
import 'package:onnx_mobile_demo/services/local_memory_service.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
    'reload model and retrieve memory after process restart',
    (tester) async {
      await tester.runAsync(() async {
        final model = ChatModelService.instance;
        await model.prepare();
        expect(model.isReady, isTrue, reason: model.error);
        final memory = LocalMemoryService.instance;
        await memory.initialize();
        final matches = await memory.search('天气怎么样', limit: 20);
        expect(matches.any((item) => item.text == '当前天气怎么样？'), isTrue);
        final turns = await memory.recentConversationMessages(limit: 40);
        expect(turns.any((item) => item.text.contains('测试插话第')), isTrue);
        debugPrint('CHAT_TEST restart_model_and_sqlite_retrieval=PASS');
      });
      await tester.pumpWidget(const DemoApp());
      await tester.pumpAndSettle();
      await tester.tap(find.text('端侧对话与记忆'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsOneWidget);
      expect(find.text('离线对话模型已就绪 · 本机记忆 RAG'), findsOneWidget);

      debugPrint('CHAT_TEST restart_conversation_page=PASS');
    },
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
