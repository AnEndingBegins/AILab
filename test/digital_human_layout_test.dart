import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:onnx_mobile_demo/features/digital_human/presentation/digital_human_page.dart';
import 'package:onnx_mobile_demo/features/digital_human/viewmodel/digital_human_view_model.dart';
import 'digital_human_session_test.dart' show FakeBridge;

void main() {
  testWidgets('transparent history fits portrait, landscape and keyboard', (
    tester,
  ) async {
    final bridge = FakeBridge();
    final vm = DigitalHumanViewModel(bridge: bridge);
    await tester.pump();
    await vm.send('今天想聊什么？');
    bridge.emit(vm.session, 'reply', '可以聊聊今天的心情，也可以一起安排明天的计划。');
    bridge.emit(vm.session, 'idle');
    for (final size in [const Size(360, 800), const Size(800, 360)]) {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      for (final keyboard in [0.0, 180.0]) {
        await tester.pumpWidget(
          ProviderScope(
            overrides: [digitalHumanProvider.overrideWith((ref) => vm)],
            child: MaterialApp(
              home: MediaQuery(
                data: MediaQueryData(
                  size: size,
                  viewInsets: EdgeInsets.only(bottom: keyboard),
                  textScaler: TextScaler.linear(1.5),
                ),
                child: const DigitalHumanPage(),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(tester.takeException(), isNull);
        expect(find.byTooltip('发送'), findsOneWidget);
        expect(find.text('可以聊聊今天的心情，也可以一起安排明天的计划。'), findsOneWidget);
      }
    }
    await tester.pumpWidget(const SizedBox());
    await bridge.controller.close();
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}
