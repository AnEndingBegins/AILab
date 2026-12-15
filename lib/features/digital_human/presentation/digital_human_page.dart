import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../core/base/base_page.dart';
import '../viewmodel/digital_human_view_model.dart';
import '../../../plugins/models/digital_human/native_bridge.dart';

class DigitalHumanPage extends BasePage {
  const DigitalHumanPage({super.key});
  @override
  BaseState<DigitalHumanPage> createState() => _DigitalHumanPageState();
}

class _DigitalHumanPageState extends BaseState<DigitalHumanPage>
    with WidgetsBindingObserver {
  final _input = TextEditingController();
  static const _ink = Color(0xff172021);
  static const _textShadow = [
    Shadow(color: Colors.white, blurRadius: 4, offset: Offset(-1, -1)),
    Shadow(color: Colors.white, blurRadius: 4, offset: Offset(1, 1)),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(const NativeDigitalHumanBridge().avatarVisible(true));
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      unawaited(ref.read(digitalHumanProvider).interrupt());
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(const NativeDigitalHumanBridge().avatarVisible(false));
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vm = ref.watch(digitalHumanProvider);
    final colors = Theme.of(context).colorScheme;
    final avatarTextureId = vm.capabilities['avatarTextureId'];
    void send() {
      if (_input.text.trim().isEmpty) return;
      unawaited(vm.send(_input.text));
      _input.clear();
      FocusScope.of(context).unfocus();
    }

    return Scaffold(
      // Keep the native viewport stable when the keyboard opens.
      resizeToAvoidBottomInset: false,
      backgroundColor: const Color(0xfff5f7fa),
      body: Stack(
        fit: StackFit.expand,
        children: [
          vm.capabilities['live2d'] == true &&
                  defaultTargetPlatform == TargetPlatform.android
              ? avatarTextureId is int
                    ? GestureDetector(
                        onTap: () => unawaited(vm.bridge.tapAvatar()),
                        child: Texture(textureId: avatarTextureId),
                      )
                    : const Center(child: CircularProgressIndicator())
              : Center(
                  child: Text(
                    vm.busy && !vm.ready ? '正在准备 Hiyori' : 'Hiyori 模型未就绪',
                  ),
                ),
          Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.only(left: 20, right: 8),
                    child: Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Hiyori',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                              color: _ink,
                              shadows: _textShadow,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: vm.speech ? '关闭语音回复' : '开启语音回复',
                          color: _ink,
                          onPressed: vm.toggleSpeech,
                          icon: Icon(
                            vm.speech
                                ? Icons.volume_up_outlined
                                : Icons.volume_off_outlined,
                          ),
                        ),
                        IconButton(
                          tooltip: vm.smile ? '恢复表情' : '微笑',
                          color: _ink,
                          onPressed: vm.capabilities['live2d'] == true
                              ? vm.toggleSmile
                              : null,
                          icon: Icon(
                            vm.smile
                                ? Icons.sentiment_very_satisfied
                                : Icons.sentiment_satisfied,
                          ),
                        ),
                        IconButton(
                          tooltip: '停止',
                          color: _ink,
                          onPressed: vm.busy ? vm.interrupt : null,
                          icon: const Icon(Icons.stop_circle_outlined),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      children: [
                        if (vm.busy)
                          const Padding(
                            padding: EdgeInsets.only(right: 8),
                            child: SizedBox.square(
                              dimension: 12,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            ),
                          ),
                        Expanded(
                          child: Text(
                            vm.status,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: _ink,
                              fontSize: 13,
                              shadows: _textShadow,
                            ),
                          ),
                        ),
                        if (!vm.ready && !vm.busy)
                          IconButton(
                            tooltip: '重新加载',
                            onPressed: vm.initialize,
                            icon: const Icon(Icons.refresh),
                          ),
                      ],
                    ),
                  ),
                  const Spacer(flex: 5),
                  Expanded(
                    flex: 4,
                    child: ListView.builder(
                      reverse: true,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
                      itemCount:
                          vm.messages.length + (vm.partial.isEmpty ? 0 : 1),
                      itemBuilder: (context, index) {
                        final streaming = vm.partial.isNotEmpty && index == 0;
                        final item = streaming
                            ? (user: vm.listening, text: vm.partial)
                            : vm.messages[vm.messages.length -
                                  1 -
                                  index +
                                  (vm.partial.isEmpty ? 0 : 1)];
                        return Align(
                          alignment: item.user
                              ? Alignment.centerRight
                              : Alignment.centerLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 16),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 520),
                              child: Column(
                                crossAxisAlignment: item.user
                                    ? CrossAxisAlignment.end
                                    : CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    item.user ? '我' : 'Hiyori',
                                    style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: _ink,
                                      shadows: _textShadow,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  SelectableText(
                                    item.text,
                                    style: const TextStyle(
                                      color: _ink,
                                      fontSize: 17,
                                      height: 1.5,
                                      shadows: _textShadow,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        IconButton.filledTonal(
                          tooltip: vm.listening ? '结束录音' : '语音输入',
                          onPressed:
                              vm.listening ||
                                  vm.ready &&
                                      !vm.busy &&
                                      vm.capabilities['asr'] == true
                              ? vm.microphone
                              : null,
                          icon: Icon(vm.listening ? Icons.mic : Icons.mic_none),
                          color: vm.listening ? colors.error : null,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: TextField(
                            controller: _input,
                            enabled: vm.ready && !vm.busy,
                            minLines: 1,
                            maxLines: 3,
                            maxLength: 1024,
                            style: const TextStyle(color: _ink),
                            decoration: InputDecoration(
                              hintText: '说点什么',
                              hintStyle: const TextStyle(
                                color: Color(0xff596365),
                              ),
                              counterText: '',
                              filled: true,
                              fillColor: Colors.white.withValues(alpha: .92),
                              border: const OutlineInputBorder(
                                borderRadius: BorderRadius.all(
                                  Radius.circular(8),
                                ),
                              ),
                            ),
                            onSubmitted: (_) => send(),
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton.filled(
                          tooltip: '发送',
                          onPressed: vm.ready && !vm.busy ? send : null,
                          icon: const Icon(Icons.arrow_upward_rounded),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
