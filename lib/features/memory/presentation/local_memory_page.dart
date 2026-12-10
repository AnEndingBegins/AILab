import 'package:onnx_mobile_demo/core/base/base_page.dart';
import 'package:flutter/material.dart';

import 'package:onnx_mobile_demo/services/local_memory_service.dart';
import 'package:onnx_mobile_demo/features/memory/viewmodel/memory_view_model.dart';

class LocalMemoryPage extends BasePage {
  const LocalMemoryPage({super.key});

  @override
  BaseState<LocalMemoryPage> createState() => _LocalMemoryPageState();
}

class _LocalMemoryPageState extends BaseState<LocalMemoryPage> {
  final _queryController = TextEditingController();
  MemoryViewModel get _vm => ref.read(memoryViewModelProvider);
  List<LocalMemory> get _items => ref.watch(memoryViewModelProvider).items;
  bool get _loading => ref.watch(memoryViewModelProvider).loading;
  bool get _searching => ref.watch(memoryViewModelProvider).searching;
  bool get _hasSearched => ref.watch(memoryViewModelProvider).hasSearched;
  int get _count => ref.watch(memoryViewModelProvider).count;
  String? get _error => ref.watch(memoryViewModelProvider).error;

  @override
  void initState() {
    super.initState();
    _loadRecent();
  }

  Future<void> _loadRecent() => _vm.loadRecent();

  Future<void> _search() async {
    final query = _queryController.text.trim();
    if (query.isEmpty || _searching) return;
    FocusScope.of(context).unfocus();
    await _vm.search(query);
  }

  Future<void> _addMemory() async {
    final controller = TextEditingController();
    final content = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('添加一条记忆'),
        content: TextField(
          controller: controller,
          autofocus: true,
          minLines: 4,
          maxLines: 8,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            hintText: '写下稍后想找回的内容…',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: const Text('保存到本机'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (content == null || content.trim().isEmpty || !mounted) return;
    try {
      final saved = await _vm.add(content);
      if (!saved || !mounted) return;
      _queryController.clear();
      await _loadRecent();
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('已保存到本机，重启后仍可检索。')));
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('保存失败：$error')));
      }
    }
  }

  Future<void> _delete(LocalMemory item) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('删除这条记忆？'),
        content: const Text('删除后，本机语义检索也不会再返回它。'),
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
    if (confirmed != true) return;
    final deleted = await _vm.delete(item);
    if (!deleted) return;
    if (_hasSearched && _queryController.text.trim().isNotEmpty) {
      await _search();
    } else {
      await _loadRecent();
    }
  }

  String _time(DateTime value) =>
      '${value.year}/${value.month.toString().padLeft(2, '0')}/${value.day.toString().padLeft(2, '0')}  ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _queryController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('本地记忆'),
        actions: [
          IconButton(
            tooltip: '添加记忆',
            onPressed: _loading ? null : _addMemory,
            icon: const Icon(Icons.add_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 30),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF10263B), Color(0xFF3154A6)],
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(
                        Icons.psychology_alt_rounded,
                        color: Color(0xFFC7C5FF),
                      ),
                      SizedBox(width: 8),
                      Text(
                        '只在这台设备上处理',
                        style: TextStyle(
                          color: Color(0xFFDAD8FF),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text(
                    '记下的内容，之后找得回来。',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    '本地 BGE 中文向量模型 · SQLite 持久保存 · 重启后仍可检索',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: .78),
                      height: 1.4,
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _queryController,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              minLines: 1,
              maxLines: 3,
              decoration: InputDecoration(
                hintText: '用自己的话搜索之前记下的内容',
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: IconButton(
                  tooltip: '语义搜索',
                  onPressed: _searching || _loading ? null : _search,
                  icon: _searching
                      ? const SizedBox.square(
                          dimension: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.arrow_forward_rounded),
                ),
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(17),
                  borderSide: BorderSide(color: colors.outlineVariant),
                ),
              ),
            ),
            const SizedBox(height: 9),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '例如：我上次提到想带孩子去哪儿？',
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: _loading ? null : _addMemory,
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('写一条'),
                ),
              ],
            ),
            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 30),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              _Notice(text: _error!, color: colors.error),
              if (!_loading)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    onPressed: _loadRecent,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('重试'),
                  ),
                ),
            ],
            if (!_loading && _error == null) ...[
              const SizedBox(height: 18),
              Row(
                children: [
                  Text(
                    _hasSearched ? '相关记忆' : '最近记下的内容',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const Spacer(),
                  Text(
                    _hasSearched ? '${_items.length} 条命中' : '共 $_count 条',
                    style: TextStyle(
                      color: colors.onSurfaceVariant,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (_items.isEmpty)
                _Notice(
                  text: _hasSearched
                      ? '没有找到足够相关的记忆。试试换种说法，或先保存一段内容。'
                      : '还没有本地记忆。可以手动添加，或在语音识别后点“保存到记忆”。',
                  color: colors.onSurfaceVariant,
                )
              else
                ..._items.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _MemoryCard(
                      item: item,
                      time: _time(item.createdAt),
                      onDelete: () => _delete(item),
                    ),
                  ),
                ),
              const SizedBox(height: 12),
              Text(
                '记忆保存在本机应用数据库中，不会上传。卸载应用或清除应用数据后会被删除。',
                style: TextStyle(
                  color: colors.onSurfaceVariant,
                  fontSize: 12,
                  height: 1.45,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MemoryCard extends StatelessWidget {
  const _MemoryCard({
    required this.item,
    required this.time,
    required this.onDelete,
  });
  final LocalMemory item;
  final String time;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.fromLTRB(15, 13, 8, 13),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  '$time  ·  ${item.source}',
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: 11,
                  ),
                ),
              ),
              if (item.similarity != null)
                Text(
                  '相关度 ${(item.similarity! * 100).round()}%',
                  style: const TextStyle(
                    color: Color(0xFF3154A6),
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              IconButton(
                tooltip: '删除记忆',
                visualDensity: VisualDensity.compact,
                onPressed: onDelete,
                icon: const Icon(Icons.delete_outline_rounded, size: 19),
              ),
            ],
          ),
          Text(item.text, style: const TextStyle(height: 1.45, fontSize: 14)),
          if (item.matchedText != null && item.matchedText != item.text) ...[
            const SizedBox(height: 8),
            Text(
              '匹配片段：${item.matchedText}',
              style: TextStyle(color: colors.onSurfaceVariant, fontSize: 12),
            ),
          ],
        ],
      ),
    );
  }
}

class _Notice extends StatelessWidget {
  const _Notice({required this.text, required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .07),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Text(
      text,
      style: TextStyle(color: color, height: 1.45, fontSize: 13),
    ),
  );
}
