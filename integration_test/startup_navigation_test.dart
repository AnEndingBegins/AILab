import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:onnx_mobile_demo/main.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('startup transitions to home and GoRouter opens a feature', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: DemoApp()));
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();

    expect(find.text('本地 AI 实验室'), findsOneWidget);
    await tester.tap(find.text('离线景点助手').first);
    await tester.pumpAndSettle();
    expect(find.text('景点数据来源与许可'), findsOneWidget);
  });
}
