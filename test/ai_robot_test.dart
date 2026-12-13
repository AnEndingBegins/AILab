import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onnx_mobile_demo/features/home/presentation/widgets/ai_robot.dart';

void main() {
  testWidgets('guide jumps every fifteen seconds', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold(body: AiRobot())));
    final jumpTransform = find.byKey(
      const ValueKey('ai-guide-jump-translation'),
    );
    await tester.pump(const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 2));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(milliseconds: 150));
    final transform = tester.widget<Transform>(jumpTransform);
    expect(transform.transform.getTranslation().y, lessThan(0));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('guide runs on entry and again every ten seconds', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(body: AiRobot(runStartOffset: Offset(-90, -25))),
      ),
    );
    Offset position() {
      final transform = tester.widget<Transform>(
        find.byKey(const ValueKey('ai-guide-run-translation')),
      );
      final translation = transform.transform.getTranslation();
      return Offset(translation.x, translation.y);
    }

    expect(position(), const Offset(-90, -25));
    await tester.pump(const Duration(milliseconds: 1500));
    expect(position(), Offset.zero);
    await tester.pump(const Duration(seconds: 9));
    expect(position().dx, lessThan(0));
    await tester.pump(const Duration(milliseconds: 1500));
    expect(position(), Offset.zero);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 11));
  });
}
