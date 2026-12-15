import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:onnx_mobile_demo/main.dart' as app;
import 'package:onnx_mobile_demo/features/digital_human/presentation/digital_human_page.dart';
import 'package:onnx_mobile_demo/features/digital_human/viewmodel/digital_human_view_model.dart';
import 'package:onnx_mobile_demo/app/router/app_router.dart';

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('offline reply, interrupt, microphone, page exit and reentry', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: app.DemoApp()));
    Future<void> waitFor(bool Function() condition, [int seconds = 120]) async {
      for (var i = 0; i < seconds * 2 && !condition(); i++) {
        await tester.pump(const Duration(milliseconds: 500));
      }
      expect(condition(), isTrue);
    }

    await waitFor(() => find.byType(DigitalHumanPage).evaluate().isNotEmpty);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(DigitalHumanPage)),
    );
    var vm = container.read(digitalHumanProvider);
    await waitFor(() => !vm.busy);
    // A fresh test install can clear app storage; allow host-side adb provisioning.
    for (var i = 0; i < 60 && !vm.ready; i++) {
      await tester.pump(const Duration(seconds: 2));
      await vm.initialize();
      await tester.pump();
    }
    expect(vm.ready, isTrue, reason: vm.status);
    expect(vm.capabilities['live2d'], isTrue);
    vm.toggleSpeech();
    await vm.send('你好，请用一句话介绍自己。');
    await waitFor(() => !vm.busy);
    expect(
      vm.messages.where((m) => !m.user && m.text.isNotEmpty),
      isNotEmpty,
      reason: vm.status,
    );
    vm.toggleSpeech();
    await vm.send('请说你好。');
    await waitFor(() => !vm.busy, 240);
    expect(vm.failed, isFalse, reason: vm.status);
    expect(vm.messages.where((m) => !m.user).length, 2, reason: vm.status);
    await vm.send('请说：你好，我是你的离线助手，很高兴和你一起聊天。');
    await waitFor(() => vm.status.startsWith('正在播放') || !vm.busy, 150);
    expect(vm.failed, isFalse, reason: vm.status);
    expect(vm.busy, isTrue, reason: 'Must interrupt actual streaming playback');
    await tester.pump(const Duration(milliseconds: 350));
    await vm.interrupt();
    expect(vm.busy, isFalse);
    await vm.microphone();
    await tester.pump(const Duration(seconds: 5));
    await vm.microphone();
    await waitFor(() => !vm.busy);
    expect(vm.failed, isFalse, reason: vm.status);
    await vm.send('请介绍一下自己。');
    await waitFor(() => vm.status.startsWith('正在播放') || !vm.busy, 150);
    expect(vm.failed, isFalse, reason: vm.status);
    final old = vm.session;
    container.read(appRouterProvider).go('/startup');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle(const Duration(seconds: 3));
    await waitFor(() => find.byType(DigitalHumanPage).evaluate().isNotEmpty);
    vm = container.read(digitalHumanProvider);
    await waitFor(() => !vm.busy);
    expect(vm.session, isNot(old));
    expect(vm.ready, isTrue, reason: vm.status);
  });
}
