import 'package:onnx_mobile_demo/core/base/base_page.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import 'package:onnx_mobile_demo/services/chat_model_service.dart';
import 'package:onnx_mobile_demo/services/local_memory_service.dart';
import 'package:onnx_mobile_demo/features/asr/presentation/asr_page.dart';
import 'package:onnx_mobile_demo/features/memory/presentation/local_memory_page.dart';

class ConversationPage extends BasePage {
  const ConversationPage({super.key});

  @override
  BaseState<ConversationPage> createState() => _ConversationPageState();
}

class _ConversationPageState extends BaseState<ConversationPage> {
  final _controller = TextEditingController();
  final _scrollController = ScrollController();
  final _memory = LocalMemoryService.instance;
  final _chatModel = ChatModelService.instance;
  final List<_ConversationMessage> _messages = [];
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _chatModel.addListener(_onModelChanged);
    _restoreRecentTurns();
    unawaited(_chatModel.prepare());
  }

  Future<void> _restoreRecentTurns() async {
    try {
      final turns = await _memory.recentConversationMessages(limit: 30);
      if (!mounted) return;
      setState(() {
        _messages.addAll(
          turns.map(
            (turn) => _ConversationMessage(
              text: turn.text,
              isUser: turn.role == 'user',
              timestamp: turn.createdAt,
            ),
          ),
        );
        if (_messages.isEmpty) {
          _messages.add(
            _ConversationMessage(
              text: '你好，我可以记住这次对话。你可以用文字输入，也可以点麦克风说话；之后再问我“之前聊过什么”，我会从本机记忆中检索。',
              isUser: false,
            ),
          );
        }
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loading = false;
          _error = '本地对话准备失败：$error';
        });
      }
    }
  }

  void _onModelChanged() {
    if (mounted) setState(() {});
  }

  String get _modelStatusText => switch (_chatModel.status) {
    ChatModelStatus.checking => '正在检查离线模型…',
    ChatModelStatus.missing => '记忆 RAG 已就绪 · 可选下载聊天模型',
    ChatModelStatus.downloading =>
      '正在下载模型 ${(100 * _chatModel.progress).round()}%',
    ChatModelStatus.verifying => '正在校验模型文件…',
    ChatModelStatus.loading => '正在加载离线模型…',
    ChatModelStatus.ready => '离线对话模型已就绪 · 本机记忆 RAG',
    ChatModelStatus.error => '模型不可用 · 本机记忆检索仍可使用',
  };

  Future<void> _showModelManager() async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AnimatedBuilder(
        animation: _chatModel,
        builder: (context, _) {
          final downloading = _chatModel.status == ChatModelStatus.downloading;
          final loading =
              _chatModel.status == ChatModelStatus.loading ||
              _chatModel.status == ChatModelStatus.verifying ||
              _chatModel.status == ChatModelStatus.checking;
          return AlertDialog(
            title: const Text('离线对话模型'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${_chatModel.modelDisplayName} · ${modelSizeLabel()}'),
                const SizedBox(height: 8),
                const Text(
                  '下载后保存在本机。完成校验和加载后即可在当前对话中生成回复；无需重启 App。',
                  style: TextStyle(height: 1.4),
                ),
                const SizedBox(height: 14),
                Text(_modelStatusText),
                if (downloading) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: _chatModel.progress),
                ],
                if (loading) ...[
                  const SizedBox(height: 8),
                  const LinearProgressIndicator(),
                ],
                if (_chatModel.error != null) ...[
                  const SizedBox(height: 8),
                  Text(
                    _chatModel.error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('关闭'),
              ),
              if (_chatModel.isReady)
                TextButton(
                  onPressed: () async {
                    final confirmed = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: const Text('删除离线模型？'),
                        content: const Text('将从本机删除模型文件，之后需要重新下载才能生成回复。'),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: const Text('取消'),
                          ),
                          FilledButton.tonal(
                            onPressed: () => Navigator.pop(context, true),
                            child: const Text('删除'),
                          ),
                        ],
                      ),
                    );
                    if (confirmed == true) {
                      await _chatModel.deleteModel();
                      if (dialogContext.mounted) Navigator.pop(dialogContext);
                    }
                  },
                  child: const Text('删除模型'),
                )
              else if (!downloading && !loading)
                FilledButton.icon(
                  onPressed: () => unawaited(_chatModel.downloadAndLoad()),
                  icon: const Icon(Icons.download_rounded),
                  label: Text(
                    _chatModel.status == ChatModelStatus.error
                        ? '重试下载 / 加载'
                        : '下载并加载',
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  Future<void> _openVoiceInput() async {
    if (_busy) return;
    final text = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => const AsrTestPage(selectForConversation: true),
      ),
    );
    if (!mounted || text == null || text.trim().isEmpty) return;
    _controller.text = text.trim();
    await _send();
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _busy) return;
    FocusScope.of(context).unfocus();
    _controller.clear();
    setState(() {
      _busy = true;
      _error = null;
      _messages.add(_ConversationMessage(text: text, isUser: true));
    });

    try {
      // Retrieve before writing the current turn, so it cannot match itself.
      final matches = await _retrievePastTurn(text);
      await _memory.addMemory(text, source: '对话');
      await _memory.addConversationMessage(role: 'user', text: text);
      if (!mounted) return;

      final isRecallWithMatches =
          matches.isNotEmpty &&
          RegExp(r'之前|刚才|上次|以前|问过|说过|提过|聊过|提到过|记得').hasMatch(text);
      if (_chatModel.isReady && !isRecallWithMatches) {
        final turns = await _memory.recentConversationMessages(limit: 20);
        final history = turns
            .map((turn) => (role: turn.role, text: turn.text))
            .toList();
        if (!mounted) return;
        final assistantIndex = _messages.length;
        setState(() {
          _messages.add(
            _ConversationMessage(text: '', isUser: false, references: matches),
          );
        });
        final answer = StringBuffer();
        await for (final token in _chatModel.generate(
          history: history,
          memories: matches.map((item) => item.text).toList(),
        )) {
          answer.write(token);
          if (mounted) {
            setState(() {
              _messages[assistantIndex] = _ConversationMessage(
                text: answer.toString(),
                isUser: false,
                references: matches,
              );
            });
            _scrollToLatest();
          }
        }
        final generated = answer.toString().trim();
        if (generated.isEmpty) throw StateError('模型没有生成文字回复。');
        await _memory.addConversationMessage(
          role: 'assistant',
          text: generated,
        );
      } else {
        final answer = _composeReply(text, matches);
        await _memory.addConversationMessage(role: 'assistant', text: answer);
        if (!mounted) return;
        setState(() {
          _messages.add(
            _ConversationMessage(
              text: answer,
              isUser: false,
              references: matches,
            ),
          );
        });
      }
      _scrollToLatest();
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = '对话处理失败：$error';
          if (_messages.isNotEmpty &&
              !_messages.last.isUser &&
              _messages.last.text.isEmpty) {
            _messages.removeLast();
          }
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<List<LocalMemory>> _retrievePastTurn(String text) async {
    final queries = <String>{text};
    final recall = RegExp(
      r'(?:我)?(?:之前|刚才|上次|以前)?(?:有没有|是否)?(?:问过|说过|提过|聊过|提到过)(.+)',
    ).firstMatch(text);
    if (recall != null) {
      final subject = recall
          .group(1)!
          .replaceAll(RegExp(r'[吗么呢吧呀？?！!。,.，]+$'), '')
          .trim();
      if (subject.isNotEmpty) queries.add(subject);
    }
    if (RegExp(r'天气|气温|下雨|晴天').hasMatch(text)) {
      queries.add('天气怎么样');
    }

    final best = <int, LocalMemory>{};
    for (final query in queries) {
      for (final item in await _memory.search(query, limit: 8)) {
        final old = best[item.id];
        if (old == null || (item.similarity ?? 0) > (old.similarity ?? 0)) {
          best[item.id] = item;
        }
      }
    }
    final results = best.values.toList()
      ..sort((a, b) => (b.similarity ?? 0).compareTo(a.similarity ?? 0));
    return results
        .where((item) => (item.similarity ?? 0) >= 0.20)
        .take(4)
        .toList();
  }

  String _composeReply(String text, List<LocalMemory> matches) {
    final isRecall = RegExp(r'之前|刚才|上次|以前|问过|说过|提过|聊过|提到过|记得').hasMatch(text);
    if (isRecall) {
      if (matches.isEmpty) {
        return '我在本机已保存的对话里暂时没找到相关内容。之后在这个页面发送的文字和语音会自动保存，可以再换个关键词问我。';
      }
      final top = matches.first;
      return '找到了。你之前提到过：\n\n“${top.text}”\n\n这是从本机对话记忆中检索到的内容。';
    }
    if (RegExp(r'天气|气温|下雨|晴天').hasMatch(text)) {
      return '我已把这个问题记在本机。当前离线演示没有接入天气数据源，因此不能确认实时天气；之后你可以问我“我之前问过天气吗”，我会检索这段对话。';
    }
    if (matches.isNotEmpty && (matches.first.similarity ?? 0) >= 0.32) {
      return '我找到了一段可能相关的旧对话，已附在下面供你继续参考。当前未加载生成模型，我先把检索到的旧对话列在下面供你参考。';
    }
    return '这句话已经保存在本机。当前版本可以记住并检索之前的对话；下载离线对话模型后，我就能在本机生成回复。';
  }

  void _scrollToLatest() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          0,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      }
    });
  }

  String _time(DateTime value) =>
      '${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _chatModel.removeListener(_onModelChanged);
    if (_busy) _chatModel.cancelGeneration();
    // Keep the shared model and download alive across navigation. The model
    // manager explicitly unloads it before deleting its file.
    _controller.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('端侧对话'),
        actions: [
          IconButton(
            tooltip: '离线对话模型',
            onPressed: _showModelManager,
            icon: Icon(
              _chatModel.isReady
                  ? Icons.cloud_done_outlined
                  : Icons.download_for_offline_outlined,
            ),
          ),
          IconButton(
            tooltip: '本地记忆',
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => const LocalMemoryPage()),
            ),
            icon: const Icon(Icons.psychology_alt_outlined),
          ),
        ],
      ),
      body: SafeArea(
        child: Column(
          children: [
            Container(
              width: double.infinity,
              margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: colors.secondaryContainer.withValues(alpha: .55),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Icon(
                    _chatModel.isReady
                        ? Icons.offline_bolt_rounded
                        : Icons.psychology_alt_outlined,
                    size: 18,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      _modelStatusText,
                      style: const TextStyle(fontSize: 12),
                    ),
                  ),
                  if (_chatModel.status == ChatModelStatus.downloading)
                    SizedBox(
                      width: 28,
                      child: Text(
                        '${(100 * _chatModel.progress).round()}%',
                        textAlign: TextAlign.end,
                        style: const TextStyle(fontSize: 11),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : ListView.builder(
                      controller: _scrollController,
                      reverse: true,
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 14),
                      itemCount: _messages.length + (_busy ? 1 : 0),
                      itemBuilder: (context, index) {
                        if (_busy && index == 0) {
                          return const _TypingIndicator();
                        }
                        final messageIndex =
                            _messages.length - 1 - (index - (_busy ? 1 : 0));
                        return _MessageBubble(
                          message: _messages[messageIndex],
                          time: _messages[messageIndex].timestamp == null
                              ? null
                              : _time(_messages[messageIndex].timestamp!),
                        );
                      },
                    ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Text(_error!, style: TextStyle(color: colors.error)),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton.filledTonal(
                    tooltip: '语音输入',
                    onPressed: _busy ? null : _openVoiceInput,
                    icon: const Icon(Icons.mic_rounded),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _controller,
                      minLines: 1,
                      maxLines: 4,
                      textInputAction: TextInputAction.send,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: '输入消息，或按住麦克风说话',
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide(color: colors.outlineVariant),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    tooltip: '发送消息',
                    onPressed: _busy ? null : _send,
                    icon: const Icon(Icons.arrow_upward_rounded),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ConversationMessage {
  const _ConversationMessage({
    required this.text,
    required this.isUser,
    this.timestamp,
    this.references = const [],
  });

  final String text;
  final bool isUser;
  final DateTime? timestamp;
  final List<LocalMemory> references;
}

class _MessageBubble extends StatelessWidget {
  const _MessageBubble({required this.message, this.time});

  final _ConversationMessage message;
  final String? time;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final alignment = message.isUser
        ? Alignment.centerRight
        : Alignment.centerLeft;
    final background = message.isUser ? colors.primary : Colors.white;
    final foreground = message.isUser ? colors.onPrimary : colors.onSurface;
    return Align(
      alignment: alignment,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width * .84,
        ),
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 5),
          padding: const EdgeInsets.fromLTRB(14, 11, 14, 9),
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.only(
              topLeft: const Radius.circular(19),
              topRight: const Radius.circular(19),
              bottomLeft: Radius.circular(message.isUser ? 19 : 5),
              bottomRight: Radius.circular(message.isUser ? 5 : 19),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                message.text,
                style: TextStyle(color: foreground, height: 1.45),
              ),
              if (time != null) ...[
                const SizedBox(height: 4),
                Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    time!,
                    style: TextStyle(
                      color: foreground.withValues(alpha: .65),
                      fontSize: 10,
                    ),
                  ),
                ),
              ],
              for (final reference in message.references)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 9),
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: colors.tertiaryContainer.withValues(alpha: .7),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '本机记忆 · ${((reference.similarity ?? 0) * 100).round()}% 相关\n${reference.text}',
                    style: TextStyle(
                      color: colors.onTertiaryContainer,
                      fontSize: 12,
                      height: 1.4,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TypingIndicator extends StatelessWidget {
  const _TypingIndicator();

  @override
  Widget build(BuildContext context) => const Align(
    alignment: Alignment.centerLeft,
    child: Padding(
      padding: EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      child: SizedBox.square(
        dimension: 18,
        child: CircularProgressIndicator(strokeWidth: 2),
      ),
    ),
  );
}
