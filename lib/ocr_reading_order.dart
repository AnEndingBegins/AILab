import 'package:flutter_paddle_ocr_v5/flutter_paddle_ocr_v5.dart';

/// Orders OCR regions as people normally read a page: top-to-bottom by line,
/// then left-to-right within each line. Native contour order can be reversed.
List<OcrResult> sortOcrResultsInReadingOrder(List<OcrResult> results) {
  final regions =
      results
          .asMap()
          .entries
          .where((entry) => entry.value.points.isNotEmpty)
          .map((entry) => _Region(entry.key, entry.value))
          .toList()
        ..sort((a, b) {
          final yOrder = a.centerY.compareTo(b.centerY);
          return yOrder != 0 ? yOrder : a.index.compareTo(b.index);
        });

  final rows = <_Row>[];
  for (final region in regions) {
    _Row? bestRow;
    var bestOverlap = 0.0;
    for (final row in rows) {
      final overlap = row.overlapRatio(region);
      if (overlap >= 0.35 && overlap > bestOverlap) {
        bestOverlap = overlap;
        bestRow = row;
      }
    }
    if (bestRow == null) {
      rows.add(_Row(region));
    } else {
      bestRow.add(region);
    }
  }

  rows.sort((a, b) {
    final yOrder = a.centerY.compareTo(b.centerY);
    return yOrder != 0 ? yOrder : a.left.compareTo(b.left);
  });

  return [
    for (final row in rows)
      ...row.regions..sort((a, b) {
        final xOrder = a.left.compareTo(b.left);
        return xOrder != 0 ? xOrder : a.index.compareTo(b.index);
      }),
  ].map((region) => region.result).toList(growable: false);
}

class _Region {
  _Region(this.index, this.result)
    : left = result.points.map((point) => point.dx).reduce(_min),
      top = result.points.map((point) => point.dy).reduce(_min),
      right = result.points.map((point) => point.dx).reduce(_max),
      bottom = result.points.map((point) => point.dy).reduce(_max);

  final int index;
  final OcrResult result;
  final double left;
  final double top;
  final double right;
  final double bottom;

  double get centerY => (top + bottom) / 2;
  double get height => (bottom - top).abs().clamp(1.0, double.infinity);

  static double _min(double a, double b) => a < b ? a : b;
  static double _max(double a, double b) => a > b ? a : b;
}

class _Row {
  _Row(_Region first)
    : regions = [first],
      top = first.top,
      bottom = first.bottom;

  final List<_Region> regions;
  double top;
  double bottom;

  double get centerY => (top + bottom) / 2;
  double get left => regions.map((region) => region.left).reduce(_Region._min);

  double overlapRatio(_Region region) {
    final intersection =
        (bottom < region.bottom ? bottom : region.bottom) -
        (top > region.top ? top : region.top);
    if (intersection <= 0) return 0;
    final smallerHeight = (bottom - top).abs() < region.height
        ? (bottom - top).abs()
        : region.height;
    return intersection / smallerHeight.clamp(1.0, double.infinity);
  }

  void add(_Region region) {
    regions.add(region);
    if (region.top < top) top = region.top;
    if (region.bottom > bottom) bottom = region.bottom;
  }
}
