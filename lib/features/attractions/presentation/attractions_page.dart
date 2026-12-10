import 'package:onnx_mobile_demo/core/base/base_page.dart';
import 'package:flutter/material.dart';

import 'package:onnx_mobile_demo/services/attraction_service.dart';
import 'package:onnx_mobile_demo/features/attractions/viewmodel/attractions_view_model.dart';
import 'package:onnx_mobile_demo/features/asr/presentation/asr_page.dart';

class AttractionsPage extends BasePage {
  const AttractionsPage({super.key});
  @override
  BaseState<AttractionsPage> createState() => _AttractionsPageState();
}

class _AttractionsPageState extends BaseState<AttractionsPage> {
  final _controller = TextEditingController();
  AttractionsViewModel get _viewModel => ref.read(attractionsViewModelProvider);
  AttractionQueryResult? get _result =>
      ref.watch(attractionsViewModelProvider).result;
  bool get _busy => ref.watch(attractionsViewModelProvider).busy;
  String? get _error => ref.watch(attractionsViewModelProvider).error;
  final _examples = const ['温州市有哪些景点', '安徽省有哪些5A景区', '合肥市有哪些景点', '推荐亲子景点'];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _showDataTerms());
  }

  Future<void> _showDataTerms() async {
    final accepted = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('景点数据来源与许可'),
        content: const SingleChildScrollView(
          child: Text(
            '温州数据来源：温州市公共数据开放平台《浙江省3A级以上旅游景区信息》，数源单位为温州市文化广电旅游局；平台更新于2026年5月28日，数据实际覆盖温州市。安徽数据来源：文化和旅游部安徽省景区名录，导入页面所列13个国家5A级景区；名录数据截止于2025年3月11日，本地核验于2026年12月10日，且未提供经纬度。\n\n'
            '温州数据按平台协议注明来源和下载日期；平台不保证数据完整、准确或及时。文化和旅游部页面未提供该名录单独开放许可，本应用仅整理名称、等级和位置事实字段并注明来源，商用或再分发前应复核许可。亲子/自然/历史标签由本应用整理，并非官方分类。',
            style: TextStyle(height: 1.5),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('暂不使用'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('我已知悉并同意'),
          ),
        ],
      ),
    );
    if (!mounted) return;
    if (accepted != true) {
      Navigator.of(context).pop();
    }
  }

  Future<void> _voiceSearch() async {
    final query = await Navigator.of(context).push<String>(
      MaterialPageRoute<String>(
        builder: (_) => const AsrTestPage(selectForAttraction: true),
      ),
    );
    if (!mounted || query == null || query.trim().isEmpty) return;
    await _search(query);
  }

  Future<void> _search([String? value]) async {
    if (value != null) _controller.text = value;
    final text = _controller.text.trim();
    if (text.isEmpty) return;
    FocusScope.of(context).unfocus();
    await _viewModel.search(text);
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text(
          '离线景点助手',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: '语音查询景点',
            onPressed: _busy ? null : _voiceSearch,
            icon: const Icon(Icons.mic_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: const LinearGradient(
                  colors: [Color(0xFF132C3D), Color(0xFF167A6D)],
                ),
              ),
              child: const Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.explore_rounded, color: Color(0xFF9DF2D8)),
                      SizedBox(width: 8),
                      Text(
                        '无需联网 · 本地查询',
                        style: TextStyle(
                          color: Color(0xFFB8F4E5),
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 14),
                  Text(
                    '想去哪里？',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 25,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    '离线目录含安徽省13个国家5A景区，以及温州市56条在册3A及以上景区。安徽名录未提供经纬度，附近查询只使用有坐标的数据。',
                    style: TextStyle(color: Colors.white70, height: 1.4),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _controller,
              textInputAction: TextInputAction.search,
              onSubmitted: (_) => _search(),
              maxLines: 2,
              minLines: 1,
              decoration: InputDecoration(
                hintText: '例如：安徽省有哪些景点，合肥市有哪些5A景区',
                filled: true,
                fillColor: Colors.white,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide(color: colors.outlineVariant),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(18),
                  borderSide: BorderSide(color: colors.outlineVariant),
                ),
                prefixIcon: const Icon(Icons.search_rounded),
                suffixIcon: IconButton(
                  onPressed: _busy ? null : () => _search(),
                  icon: const Icon(Icons.arrow_forward_rounded),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _examples
                  .map(
                    (e) => ActionChip(
                      label: Text(e),
                      onPressed: _busy ? null : () => _search(e),
                    ),
                  )
                  .toList(),
            ),
            if (_busy)
              const Padding(
                padding: EdgeInsets.all(30),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 16),
                child: _MessageCard(
                  icon: Icons.info_outline,
                  text: _error!,
                  color: const Color(0xFF9A5B12),
                ),
              ),
            if (_result != null && !_busy) ...[
              const SizedBox(height: 20),
              _MessageCard(
                icon: Icons.auto_awesome,
                text:
                    '${_result!.message}\n意图：${_intentName(_result!.intent)} · ${(100 * _result!.confidence).toStringAsFixed(0)}%',
                color: const Color(0xFF157567),
              ),
              if (_result!.detail != null) ...[
                const SizedBox(height: 12),
                _AttractionCard(item: _result!.detail!, onTap: () {}),
              ],
              if (_result!.items.isNotEmpty && _result!.detail == null) ...[
                const SizedBox(height: 16),
                Row(
                  children: [
                    const Text(
                      '查询结果',
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${_result!.items.length} 个',
                      style: TextStyle(color: colors.onSurfaceVariant),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                ..._result!.items.map(
                  (item) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _AttractionCard(
                      item: item,
                      onTap: () => _search('${item.name}详情'),
                    ),
                  ),
                ),
              ],
            ],
            const SizedBox(height: 22),
            Text(
              '数据来源：温州市公共数据开放平台《浙江省3A级以上旅游景区信息》（温州市文化广电旅游局，平台更新于 2026-05-28；66 条源记录中导入 56 条，实际覆盖温州市）；文化和旅游部安徽省景区名录（本地核验于 2026-12-10，导入页面所列 13 个国家5A景区，页面未标注数据更新时间，且未提供经纬度）。安徽名录页面未给出单独开放许可，本地仅整理名称、等级和位置等事实字段；商用再分发前请复核授权。平台不保证内容完整、准确或及时。亲子/自然/历史是本应用整理的标签，并非官方分类。',
              style: TextStyle(
                color: colors.onSurfaceVariant,
                fontSize: 12,
                height: 1.4,
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _intentName(String intent) => switch (intent) {
    'nearby' => '附近景点',
    'detail' => '景点详情',
    'category' => '类型筛选',
    'region' => '地区查询',
    _ => '景点推荐',
  };
}

class _MessageCard extends StatelessWidget {
  const _MessageCard({
    required this.icon,
    required this.text,
    required this.color,
  });
  final IconData icon;
  final String text;
  final Color color;
  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .08),
      borderRadius: BorderRadius.circular(16),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, color: color, size: 20),
        const SizedBox(width: 10),
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: color, height: 1.45, fontSize: 13),
          ),
        ),
      ],
    ),
  );
}

class _AttractionCard extends StatelessWidget {
  const _AttractionCard({required this.item, required this.onTap});
  final Attraction item;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(18),
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(18),
      child: Container(
        padding: const EdgeInsets.all(15),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFFE6EAED)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    item.name,
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFE5F5F0),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    item.displayLevel.isEmpty
                        ? item.category
                        : '${item.displayLevel} · ${item.category}',
                    style: const TextStyle(
                      color: Color(0xFF16786C),
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 7),
            Text(
              '${item.province} · ${item.city}${item.district.isEmpty ? '' : ' · ${item.district}'}${item.distanceKm == null ? '' : ' · ${item.distanceKm!.toStringAsFixed(1)} km'}',
              style: const TextStyle(fontSize: 11, color: Color(0xFF76818B)),
            ),
            const SizedBox(height: 8),
            Text(
              item.description,
              style: const TextStyle(
                height: 1.4,
                color: Color(0xFF36424D),
                fontSize: 13,
              ),
            ),
            if (item.officialType.isNotEmpty) ...[
              const SizedBox(height: 6),
              Text(
                '景区类型：${item.officialType}',
                style: const TextStyle(fontSize: 11, color: Color(0xFF76818B)),
              ),
            ],
            if (item.address.isNotEmpty) ...[
              const SizedBox(height: 7),
              Row(
                children: [
                  const Icon(
                    Icons.place_outlined,
                    size: 15,
                    color: Color(0xFF82909A),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Text(
                      item.address,
                      style: const TextStyle(
                        fontSize: 11,
                        color: Color(0xFF82909A),
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    ),
  );
}
