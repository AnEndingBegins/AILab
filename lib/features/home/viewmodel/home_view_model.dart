import 'package:flutter/material.dart';

class FeatureEntry {
  const FeatureEntry({
    required this.icon,
    required this.accent,
    required this.title,
    required this.subtitle,
    required this.tag,
    required this.route,
  });
  final IconData icon;
  final Color accent;
  final String title, subtitle, tag, route;
}

class HomeViewModel {
  const HomeViewModel();
  List<FeatureEntry> get features => const [
    FeatureEntry(
      icon: Icons.explore_rounded,
      accent: Color(0xFF16786C),
      title: '离线景点助手',
      subtitle: '按地区、类型或当前位置查询景点',
      tag: 'ONNX · SQLite · 离线',
      route: '/attractions',
    ),
    FeatureEntry(
      icon: Icons.forum_rounded,
      accent: Color(0xFF7552A4),
      title: '端侧对话与记忆',
      subtitle: '文字或离线语音交流，自动保存并回忆旧对话',
      tag: 'ASR · BGE Embedding · 本机 RAG',
      route: '/conversation',
    ),
    FeatureEntry(
      icon: Icons.psychology_alt_rounded,
      accent: Color(0xFF3154A6),
      title: '本地记忆',
      subtitle: '保存语音或文字，重启后仍可语义检索',
      tag: 'BGE · ONNX · SQLite',
      route: '/memory',
    ),
    FeatureEntry(
      icon: Icons.graphic_eq_rounded,
      accent: Color(0xFF615BEE),
      title: '离线语音识别',
      subtitle: '说出一句话，即时转成文字',
      tag: 'ASR · 中文',
      route: '/asr',
    ),
    FeatureEntry(
      icon: Icons.document_scanner_outlined,
      accent: Color(0xFF168F79),
      title: '图片文字识别',
      subtitle: '从相册或相机提取文字内容',
      tag: 'OCR · PP-OCRv6',
      route: '/ocr',
    ),
  ];
}
