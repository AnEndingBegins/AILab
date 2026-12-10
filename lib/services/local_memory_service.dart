import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:onnx_runtime_dart/onnx_runtime_dart.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

const _modelVersion = 'BAAI/bge-small-zh-v1.5-int8';
const _queryPrefix = '为这个句子生成表示以用于检索相关文章：';
const _embeddingSize = 512;
const _sequenceLimit = 256;

class LocalMemory {
  const LocalMemory({
    required this.id,
    required this.text,
    required this.source,
    required this.createdAt,
    this.similarity,
    this.matchedText,
  });

  final int id;
  final String text;
  final String source;
  final DateTime createdAt;
  final double? similarity;
  final String? matchedText;

  factory LocalMemory.fromMap(
    Map<String, Object?> row, {
    double? similarity,
    String? matchedText,
  }) => LocalMemory(
    id: row['id']! as int,
    text: row['text']! as String,
    source: row['source']! as String,
    createdAt: DateTime.parse(row['created_at']! as String).toLocal(),
    similarity: similarity,
    matchedText: matchedText,
  );
}

class SavedConversationMessage {
  const SavedConversationMessage({
    required this.id,
    required this.role,
    required this.text,
    required this.createdAt,
  });

  final int id;
  final String role;
  final String text;
  final DateTime createdAt;

  factory SavedConversationMessage.fromMap(Map<String, Object?> row) =>
      SavedConversationMessage(
        id: row['id']! as int,
        role: row['role']! as String,
        text: row['text']! as String,
        createdAt: DateTime.parse(row['created_at']! as String).toLocal(),
      );
}

class LocalMemoryService {
  LocalMemoryService._();
  static final LocalMemoryService instance = LocalMemoryService._();

  Database? _db;
  OnnxModel? _model;
  WordPieceTokenizer? _tokenizer;
  Future<void>? _initializing;

  Future<void> initialize() {
    if (_db != null && _model != null && _tokenizer != null) {
      return Future<void>.value();
    }
    return _initializing ??= _initialize().whenComplete(() {
      _initializing = null;
    });
  }

  Future<void> _initialize() async {
    final dbPath = p.join(await getDatabasesPath(), 'local_memory.sqlite');
    _db = await openDatabase(
      dbPath,
      version: 2,
      onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
      onCreate: (db, _) async {
        await db.execute('''
          CREATE TABLE memories(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            text TEXT NOT NULL,
            source TEXT NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');
        await db.execute('''
          CREATE TABLE memory_vectors(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            memory_id INTEGER NOT NULL REFERENCES memories(id) ON DELETE CASCADE,
            chunk_text TEXT NOT NULL,
            model_version TEXT NOT NULL,
            embedding BLOB NOT NULL
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_memory_vectors_model ON memory_vectors(model_version)',
        );
        await db.execute('''
          CREATE TABLE conversation_messages(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            role TEXT NOT NULL CHECK(role IN ('user', 'assistant')),
            text TEXT NOT NULL,
            created_at TEXT NOT NULL
          )
        ''');
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await db.execute('''
            CREATE TABLE conversation_messages(
              id INTEGER PRIMARY KEY AUTOINCREMENT,
              role TEXT NOT NULL CHECK(role IN ('user', 'assistant')),
              text TEXT NOT NULL,
              created_at TEXT NOT NULL
            )
          ''');
          await db.execute('''
            INSERT INTO conversation_messages(role, text, created_at)
            SELECT 'user', text, created_at
            FROM memories
            WHERE source = '对话'
            ORDER BY created_at ASC
          ''');
        }
      },
    );

    final modelBytes = await rootBundle.load(
      'assets/models/memory/bge-small-zh-v1.5-int8.onnx',
    );
    _model = OnnxModel.fromBytes(
      modelBytes.buffer.asUint8List(
        modelBytes.offsetInBytes,
        modelBytes.lengthInBytes,
      ),
    );
    _tokenizer = WordPieceTokenizer.fromJson(
      await rootBundle.loadString('assets/models/memory/tokenizer.json'),
    );
    await _model!.parallelize(workers: 2);
  }

  Future<int> addMemory(String text, {String source = '手动记录'}) async {
    await initialize();
    final cleaned = text.trim();
    if (cleaned.isEmpty) throw ArgumentError('记忆内容不能为空。');
    final chunks = _chunkText(cleaned);
    final vectors = <(String, Uint8List)>[];
    for (final chunk in chunks) {
      vectors.add((chunk, _toBytes(await _embed(chunk))));
    }
    final db = _db!;
    return db.transaction((txn) async {
      final id = await txn.insert('memories', {
        'text': cleaned,
        'source': source,
        'created_at': DateTime.now().toUtc().toIso8601String(),
      });
      for (final (chunk, vector) in vectors) {
        await txn.insert('memory_vectors', {
          'memory_id': id,
          'chunk_text': chunk,
          'model_version': _modelVersion,
          'embedding': vector,
        });
      }
      return id;
    });
  }

  Future<List<LocalMemory>> recent({int limit = 100, String? source}) async {
    await initialize();
    final rows = await _db!.query(
      'memories',
      where: source == null ? null : 'source = ?',
      whereArgs: source == null ? null : [source],
      orderBy: 'created_at DESC',
      limit: limit,
    );
    return rows.map(LocalMemory.fromMap).toList();
  }

  Future<int> addConversationMessage({
    required String role,
    required String text,
  }) async {
    if (role != 'user' && role != 'assistant') {
      throw ArgumentError.value(role, 'role', '角色必须是 user 或 assistant。');
    }
    final cleaned = text.trim();
    if (cleaned.isEmpty) throw ArgumentError('对话内容不能为空。');
    await initialize();
    return _db!.insert('conversation_messages', {
      'role': role,
      'text': cleaned,
      'created_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  Future<List<SavedConversationMessage>> recentConversationMessages({
    int limit = 40,
  }) async {
    await initialize();
    final rows = await _db!.query(
      'conversation_messages',
      orderBy: 'id DESC',
      limit: limit,
    );
    return rows.reversed.map(SavedConversationMessage.fromMap).toList();
  }

  Future<int> count() async {
    await initialize();
    final rows = await _db!.rawQuery('SELECT COUNT(*) AS count FROM memories');
    return Sqflite.firstIntValue(rows) ?? 0;
  }

  Future<List<LocalMemory>> search(String query, {int limit = 10}) async {
    await initialize();
    final cleaned = query.trim();
    if (cleaned.isEmpty) return const [];
    final queryVector = await _embed('$_queryPrefix$cleaned');
    final rows = await _db!.rawQuery(
      '''
      SELECT m.id, m.text, m.source, m.created_at, v.chunk_text, v.embedding
      FROM memories m
      JOIN memory_vectors v ON v.memory_id = m.id
      WHERE v.model_version = ?
    ''',
      [_modelVersion],
    );
    final best = <int, LocalMemory>{};
    for (final row in rows) {
      final score = _dot(
        queryVector,
        _fromBytes(row['embedding']! as Uint8List),
      );
      final id = row['id']! as int;
      final previous = best[id];
      if (previous == null || score > previous.similarity!) {
        best[id] = LocalMemory.fromMap(
          row,
          similarity: score,
          matchedText: row['chunk_text']! as String,
        );
      }
    }
    final matches = best.values.where((m) => m.similarity! >= 0.20).toList()
      ..sort((a, b) => b.similarity!.compareTo(a.similarity!));
    return matches.take(limit).toList();
  }

  Future<void> delete(int id) async {
    await initialize();
    await _db!.delete('memories', where: 'id = ?', whereArgs: [id]);
  }

  Future<Float32List> _embed(String text) async {
    final ids = _tokenizer!.encode(text, maxLength: _sequenceLimit);
    final length = ids.length;
    final inputIds = Int64List.fromList(ids);
    final attentionMask = Int64List(length)..fillRange(0, length, 1);
    final tokenTypes = Int64List(length);
    final output = await _model!.runAsync(
      {
        'input_ids': Tensor.int64(inputIds, [1, length]),
        'attention_mask': Tensor.int64(attentionMask, [1, length]),
        'token_type_ids': Tensor.int64(tokenTypes, [1, length]),
      },
      ['last_hidden_state'],
    );
    final hidden = output['last_hidden_state']!.asFloatList();
    final vector = Float32List(_embeddingSize);
    var normSquared = 0.0;
    for (var i = 0; i < _embeddingSize; i++) {
      final value = hidden[i];
      vector[i] = value;
      normSquared += value * value;
    }
    final norm = math.sqrt(normSquared);
    if (norm == 0) throw StateError('Embedding 模型输出了空向量。');
    for (var i = 0; i < vector.length; i++) {
      vector[i] /= norm;
    }
    return vector;
  }

  List<String> _chunkText(String text) {
    final sentences = text.split(RegExp(r'(?<=[。！？!?；;\n])'));
    final chunks = <String>[];
    for (final sentence in sentences) {
      final value = sentence.trim();
      if (value.isEmpty) continue;
      final runes = value.runes.toList();
      for (var start = 0; start < runes.length; start += 280) {
        chunks.add(
          String.fromCharCodes(
            runes.sublist(start, math.min(start + 280, runes.length)),
          ),
        );
      }
    }
    return chunks.isEmpty ? [text] : chunks;
  }

  Uint8List _toBytes(Float32List vector) => Uint8List.fromList(
    vector.buffer.asUint8List(vector.offsetInBytes, vector.lengthInBytes),
  );

  Float32List _fromBytes(Uint8List bytes) {
    if (bytes.lengthInBytes % Float32List.bytesPerElement != 0) {
      throw FormatException('记忆向量数据长度无效：${bytes.lengthInBytes} 字节。');
    }
    // SQLite may return a BLOB view whose offset is not 4-byte aligned.
    // Copy it so Float32List.view starts at an aligned offset.
    final alignedBytes = Uint8List.fromList(bytes);
    return Float32List.view(
      alignedBytes.buffer,
      0,
      alignedBytes.lengthInBytes ~/ Float32List.bytesPerElement,
    );
  }

  double _dot(Float32List a, Float32List b) {
    var sum = 0.0;
    for (var i = 0; i < math.min(a.length, b.length); i++) {
      sum += a[i] * b[i];
    }
    return sum;
  }
}
