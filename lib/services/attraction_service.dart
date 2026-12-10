import 'dart:typed_data';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:onnx_runtime_dart/onnx_runtime_dart.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

class Attraction {
  const Attraction({
    required this.name,
    required this.province,
    required this.city,
    required this.district,
    required this.category,
    required this.level,
    required this.officialType,
    required this.description,
    required this.address,
    required this.latitude,
    required this.longitude,
    this.distanceKm,
  });
  final String name,
      province,
      city,
      district,
      category,
      level,
      officialType,
      description,
      address;
  final double? latitude, longitude;
  final double? distanceKm;
  String get displayLevel => switch (level) {
    'AAA' => '3A',
    'AAAA' => '4A',
    'AAAAA' => '5A',
    _ => level,
  };
  factory Attraction.fromMap(Map<String, Object?> row, {double? distanceKm}) =>
      Attraction(
        name: row['name']! as String,
        province: row['province']! as String,
        city: row['city']! as String,
        district: row['district']! as String,
        category: row['category']! as String,
        level: row['level'] as String? ?? '',
        officialType: row['official_type'] as String? ?? '',
        description: row['description']! as String,
        address: row['address']! as String,
        latitude: (row['latitude'] as num?)?.toDouble(),
        longitude: (row['longitude'] as num?)?.toDouble(),
        distanceKm: distanceKm,
      );
}

class AttractionQueryResult {
  const AttractionQueryResult({
    required this.intent,
    required this.confidence,
    required this.items,
    required this.message,
    this.region,
    this.category,
    this.detail,
  });
  final String intent, message;
  final double confidence;
  final List<Attraction> items;
  final String? region, category;
  final Attraction? detail;
}

class AttractionService {
  AttractionService._();
  static final AttractionService instance = AttractionService._();
  Database? _db;
  OnnxModel? _model;
  late Map<String, int> _vocab;
  late List<String> _labels;
  late List<String> _places;
  late Map<String, String> _placeAliases;
  late List<String> _names;
  late Map<String, String> _nameAliases;

  Future<void> initialize() async {
    if (_db != null) return;
    final directory = await getDatabasesPath();
    final dbPath = p.join(directory, 'attractions_v3.sqlite');
    final databaseFile = File(dbPath);
    if (!await databaseFile.exists()) {
      final bundled = await rootBundle.load('assets/data/attractions.sqlite');
      await databaseFile.writeAsBytes(
        bundled.buffer.asUint8List(
          bundled.offsetInBytes,
          bundled.lengthInBytes,
        ),
        flush: true,
      );
    }
    _db = await openDatabase(dbPath, version: 1);
    _vocab =
        (jsonDecode(
                  await rootBundle.loadString(
                    'assets/models/attractions/vocab.json',
                  ),
                )
                as Map<String, dynamic>)
            .map((k, v) => MapEntry(k, v as int));
    _labels =
        (jsonDecode(
                  await rootBundle.loadString(
                    'assets/models/attractions/labels.json',
                  ),
                )
                as List<dynamic>)
            .cast<String>();
    final modelData = await rootBundle.load(
      'assets/models/attractions/attraction_intent.onnx',
    );
    _model = OnnxModel.fromBytes(
      modelData.buffer.asUint8List(
        modelData.offsetInBytes,
        modelData.lengthInBytes,
      ),
    );
    final dictionary =
        jsonDecode(await rootBundle.loadString('assets/data/regions.json'))
            as List<dynamic>;
    final placeRows = await _db!.rawQuery(
      'SELECT DISTINCT province AS value FROM attractions UNION SELECT DISTINCT city FROM attractions UNION SELECT DISTINCT district FROM attractions',
    );
    _places =
        <String>{
            ...dictionary.cast<String>(),
            ...placeRows.map((e) => e.values.first as String),
          }.where((place) => place.isNotEmpty).toList()
          ..sort((a, b) => b.length.compareTo(a.length));
    final placeAliases = <String, String>{
      for (final place in _places) place: place,
    };
    for (final place in _places) {
      if (place.endsWith('省') || place.endsWith('市')) {
        placeAliases.putIfAbsent(
          place.substring(0, place.length - 1),
          () => place,
        );
      }
    }
    _placeAliases = placeAliases;
    final nameRows = await _db!.query(
      'attractions',
      columns: ['name'],
      orderBy: 'length(name) DESC',
    );
    _names = nameRows.map((e) => e['name']! as String).toList();
    final aliases = <String, String>{};
    for (final name in _names) {
      aliases[name] = name;
      var shortName = name;
      for (final place in _places) {
        if (shortName.startsWith(place) && shortName.length > place.length) {
          shortName = shortName.substring(place.length);
          break;
        }
      }
      shortName = shortName.replaceFirst(RegExp(r'(旅游景区|风景区|旅游区|景区)$'), '');
      if (shortName.runes.length >= 3) {
        aliases.putIfAbsent(shortName, () => name);
      }
    }
    _nameAliases = aliases;
  }

  (String, double) classify(String text) {
    final features = Float32List(_vocab.length);
    final clean = text.toLowerCase().replaceAll(RegExp(r'[\s，。！？、；：,.!?]'), '');
    final chars = clean.runes.toList();
    for (var n = 1; n <= 3; n++) {
      for (var i = 0; i + n <= chars.length; i++) {
        final gram = String.fromCharCodes(chars.sublist(i, i + n));
        final index = _vocab[gram];
        if (index != null) features[index] += 1;
      }
    }
    final out = _model!
        .run(
          {
            'features': Tensor.float(features, [1, features.length]),
          },
          ['probabilities'],
        )['probabilities']!
        .asFloatList();
    var best = 0;
    for (var i = 1; i < out.length; i++) {
      if (out[i] > out[best]) best = i;
    }
    return (_labels[best], out[best]);
  }

  Future<AttractionQueryResult> search(
    String text, {
    Position? position,
  }) async {
    await initialize();
    final (intent, confidence) = classify(text);
    final alias = _nameAliases.keys
        .where((key) => text.contains(key))
        .firstOrNull;
    final named = alias == null ? null : _nameAliases[alias];
    final placeAlias = _placeAliases.keys
        .where((place) => text.contains(place))
        .firstOrNull;
    final region = placeAlias == null ? null : _placeAliases[placeAlias];
    final category = _categoryFrom(text);
    if (named != null &&
        (intent == 'detail' || RegExp(r'介绍|详情|地址|怎么去|值得去|了解').hasMatch(text))) {
      final rows = await _db!.query(
        'attractions',
        where: 'name = ?',
        whereArgs: [named],
        limit: 1,
      );
      final item = Attraction.fromMap(rows.first);
      return AttractionQueryResult(
        intent: 'detail',
        confidence: confidence,
        items: [item],
        detail: item,
        region: region,
        category: category,
        message:
            '${item.displayLevel}级景区 · ${item.name}'
            '${item.description.isEmpty ? '' : '：${item.description}'}'
            '${item.address.isEmpty ? '' : ' 地址：${item.address}'}',
      );
    }
    if (intent == 'nearby' || RegExp(r'附近|周边|离我最近').hasMatch(text)) {
      if (position == null) {
        return AttractionQueryResult(
          intent: 'nearby',
          confidence: confidence,
          items: const [],
          message: '需要定位权限才能按当前位置查找附近景点。',
        );
      }
      final rows = await _db!.query(
        'attractions',
        where: category == null
            ? 'latitude IS NOT NULL AND longitude IS NOT NULL'
            : "latitude IS NOT NULL AND longitude IS NOT NULL AND (',' || category || ',') LIKE ?",
        whereArgs: category == null ? null : ['%,$category,%'],
      );
      final ranked = rows.map((row) {
        final lat = (row['latitude']! as num).toDouble(),
            lon = (row['longitude']! as num).toDouble();
        final dLat = (lat - position.latitude) * math.pi / 180,
            dLon = (lon - position.longitude) * math.pi / 180;
        final a =
            math.sin(dLat / 2) * math.sin(dLat / 2) +
            math.cos(position.latitude * math.pi / 180) *
                math.cos(lat * math.pi / 180) *
                math.sin(dLon / 2) *
                math.sin(dLon / 2);
        final km = 6371 * 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
        return Attraction.fromMap(row, distanceKm: km);
      }).toList()..sort((a, b) => a.distanceKm!.compareTo(b.distanceKm!));
      final items = ranked
          .where((item) => item.distanceKm! <= 300)
          .take(8)
          .toList();
      return AttractionQueryResult(
        intent: 'nearby',
        confidence: confidence,
        items: items,
        category: category,
        message: items.isEmpty
            ? '300公里内没有可排序的景点。安徽官方名录未提供坐标，目前不参与附近搜索。'
            : '按直线距离为你找到 ${items.length} 个附近景点。',
      );
    }
    // Place and category dictionaries are extracted independently, so combined
    // requests such as “温州市适合亲子的景点” keep both constraints.
    final where = <String>[], args = <Object?>[];
    if (region != null) {
      where.add('(province = ? OR city = ? OR district = ?)');
      args.addAll([region, region, region]);
    }
    if (category != null) {
      where.add("(',' || category || ',') LIKE ?");
      args.add('%,$category,%');
    }
    if (named != null) {
      where.add('name = ?');
      args.add(named);
    }
    final rows = await _db!.query(
      'attractions',
      where: where.isEmpty ? null : where.join(' AND '),
      whereArgs: args.isEmpty ? null : args,
      orderBy: 'province, city, name',
      limit: 30,
    );
    final items = rows.map(Attraction.fromMap).toList();
    final message = items.isEmpty
        ? '没有找到匹配景点。当前数据包括安徽省13个国家5A景区和温州市56个在册3A及以上景区，可试试“安徽省有哪些景点”或“合肥市有哪些景点”。'
        : '找到 ${items.length} 个景点${region == null ? '' : ' · $region'}${category == null ? '' : ' · $category'}。';
    return AttractionQueryResult(
      intent: intent,
      confidence: confidence,
      items: items,
      message: message,
      region: region,
      category: category,
    );
  }

  String? _categoryFrom(String text) {
    if (RegExp(r'亲子|儿童|带娃|孩子|家庭').hasMatch(text)) return '亲子';
    if (RegExp(r'自然|山水|徒步|森林|湖|山景').hasMatch(text)) return '自然';
    if (RegExp(r'历史|古迹|博物馆|古建筑|文化').hasMatch(text)) return '历史';
    return null;
  }

  Future<Position?> currentPosition() async {
    if (!await Geolocator.isLocationServiceEnabled()) {
      throw StateError('请先打开手机定位服务。');
    }
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) {
      permission = await Geolocator.requestPermission();
    }
    if (permission == LocationPermission.denied ||
        permission == LocationPermission.deniedForever) {
      throw StateError('未获得定位权限，无法查询附近景点。');
    }
    return Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(
        accuracy: LocationAccuracy.medium,
        timeLimit: Duration(seconds: 12),
      ),
    );
  }

  void dispose() => _model?.dispose();
}
