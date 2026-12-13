import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_paddle_ocr_v5/flutter_paddle_ocr_v5.dart';
import 'package:onnx_mobile_demo/main.dart';
import 'package:onnx_mobile_demo/features/home/presentation/home_page.dart';
import 'package:onnx_mobile_demo/ocr_reading_order.dart';

void main() {
  testWidgets('renders feature launchers', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: HomePage())),
    );
    expect(find.text('本地 AI 实验室'), findsOneWidget);
    expect(find.text('离线语音识别'), findsOneWidget);
    expect(find.text('图片文字识别'), findsOneWidget);
  });

  testWidgets('robot greets and waves when tapped', (tester) async {
    await tester.pumpWidget(
      const ProviderScope(child: MaterialApp(home: HomePage())),
    );
    final robot = find.bySemanticsLabel('可点击的智能机器人');
    expect(robot, findsOneWidget);
    await tester.tap(robot);
    await tester.pump(const Duration(milliseconds: 250));
    expect(find.text('嗨！今天想体验什么？'), findsOneWidget);
  });
  testWidgets('shows animated branded startup screen', (tester) async {
    await tester.pumpWidget(const DemoApp());
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.text('LOCAL INTELLIGENCE'), findsOneWidget);
    expect(find.text('让智能，留在你的设备里'), findsOneWidget);
  });

  test('sorts OCR regions top-to-bottom and left-to-right by their boxes', () {
    OcrResult region(String text, double left, double top) => OcrResult(
      text: text,
      confidence: 0.9,
      points: [
        Offset(left, top),
        Offset(left + 40, top),
        Offset(left + 40, top + 16),
        Offset(left, top + 16),
      ],
    );

    final results = sortOcrResultsInReadingOrder([
      region('第二行右侧', 120, 48),
      region('第一行右侧', 120, 10),
      region('第二行左侧', 8, 50),
      region('第一行左侧', 8, 8),
    ]);

    expect(results.map((result) => result.text), [
      '第一行左侧',
      '第一行右侧',
      '第二行左侧',
      '第二行右侧',
    ]);
  });
}
