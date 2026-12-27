import 'dart:io' show Platform;

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Penyimpanan riwayat chat lokal (SQLite) per sesi.
///
/// - Tabel `sessions`: daftar sesi + judul (prompt user pertama) + waktu.
/// - Tabel `messages`: isi chat per sesi (user/assistant/thought/tool/info).
///
/// Semua method aman-dipanggil-di-mana-saja: kalau platform tidak mendukung
/// SQLite (mis. Windows desktop tanpa ffi) error ditelan, aplikasi tetap
/// jalan hanya tanpa riwayat lokal.
class ChatStore {
  static Database? _db;

  static bool _ffiReady = false;

  static Future<Database> _open() async {
    if (_db != null) return _db!;
    // Desktop (Windows/macOS/Linux): implementasi ffi + folder App Support;
    // Android/iOS: sqflite bawaan. Riwayat lokal jalan di semua platform.
    late final String dir;
    if (!Platform.isAndroid && !Platform.isIOS) {
      if (!_ffiReady) {
        sqfliteFfiInit();
        _ffiReady = true;
      }
      databaseFactory = databaseFactoryFfi;
      final sup = await getApplicationSupportDirectory();
      dir = sup.path;
    } else {
      dir = await getDatabasesPath();
    }
    final db = await openDatabase(
      p.join(dir, 'goose_aye_chat.db'),
      version: 1,
      onCreate: (db, v) async {
        await db.execute('''
          CREATE TABLE sessions(
            session_id TEXT PRIMARY KEY,
            title TEXT NOT NULL DEFAULT '',
            updated_at INTEGER NOT NULL DEFAULT 0
          )
        ''');
        await db.execute('''
          CREATE TABLE messages(
            id INTEGER PRIMARY KEY AUTOINCREMENT,
            session_id TEXT NOT NULL,
            kind TEXT NOT NULL,
            content TEXT NOT NULL,
            created_at INTEGER NOT NULL,
            extra TEXT
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_messages_session ON messages(session_id, id)',
        );
      },
    );
    _db = db;
    return db;
  }

  static Future<void> upsertSession(String sessionId, String title) async {
    try {
      if (sessionId.isEmpty) return;
      final db = await _open();
      await db.insert('sessions', {
        'session_id': sessionId,
        'title': title,
        'updated_at': DateTime.now().millisecondsSinceEpoch,
      }, conflictAlgorithm: ConflictAlgorithm.replace);
    } catch (_) {}
  }

  static Future<void> saveMessage(
    String sessionId,
    String kind,
    String content, {
    String? extra,
  }) async {
    if (sessionId.isEmpty) return;
    final db = await _open();
    await db.insert('messages', {
      'session_id': sessionId,
      'kind': kind,
      'content': content,
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'extra': extra,
    });
  }

  static Future<List<Map<String, Object?>>> loadMessages(
    String sessionId,
  ) async {
    final db = await _open();
    return db.query(
      'messages',
      where: 'session_id = ?',
      whereArgs: [sessionId],
      orderBy: 'id ASC',
    );
  }

  static Future<List<Map<String, Object?>>> listSessions() async {
    final db = await _open();
    return db.query('sessions', orderBy: 'updated_at DESC');
  }

  /// Halaman pesan terakhir (atau sebelum [beforeId]) - untuk pagination.
  static Future<List<Map<String, Object?>>> loadMessagesPage(
    String sessionId, {
    int limit = 50,
    int? beforeId,
  }) async {
    final db = await _open();
    final rows = await db.query(
      'messages',
      where: beforeId == null ? 'session_id = ?' : 'session_id = ? AND id < ?',
      whereArgs: beforeId == null ? [sessionId] : [sessionId, beforeId],
      orderBy: 'id DESC',
      limit: limit,
    );
    return rows.reversed.toList();
  }

  static Future<int> countMessages(String sessionId) async {
    final db = await _open();
    final r = await db.rawQuery(
      'SELECT COUNT(*) AS c FROM messages WHERE session_id = ?',
      [sessionId],
    );
    return (r.first['c'] as int?) ?? 0;
  }

  /// Cari di SEMUA chat: cocokkan JUDUL sesi + ISI pesan.
  /// Judul cocok -> baris kind='' (level chat). Isi cocok -> per pesan.
  static Future<List<Map<String, Object?>>> searchMessages(
    String query, {
    int limit = 60,
  }) async {
    final q = query.trim();
    if (q.isEmpty) return const [];
    final db = await _open();
    final like = '%${_likeEscape(q)}%';
    // 1) Judul sesi yang cocok.
    final titleRows = await db.rawQuery(
      "SELECT s.session_id AS session_id, s.title AS title, '' AS kind, "
      "'' AS content, s.updated_at AS created_at "
      "FROM sessions s WHERE s.title LIKE ? ESCAPE '\\' "
      "ORDER BY s.updated_at DESC LIMIT ?",
      [like, limit],
    );
    // 2) Pesan yang isinya cocok.
    final msgRows = await db.rawQuery(
      "SELECT m.session_id AS session_id, s.title AS title, m.kind AS kind, "
      "m.content AS content, m.created_at AS created_at "
      "FROM messages m LEFT JOIN sessions s ON s.session_id = m.session_id "
      "WHERE m.content LIKE ? ESCAPE '\\' "
      "ORDER BY m.created_at DESC LIMIT ?",
      [like, limit],
    );
    final seen = <String>{};
    final out = <Map<String, Object?>>[];
    for (final r in titleRows) {
      if (seen.add('${r['session_id']}')) out.add(r);
    }
    for (final r in msgRows) {
      if (out.length >= limit) break;
      if (seen.add('${r['session_id']}|${r['created_at']}')) out.add(r);
    }
    return out;
  }

  static String _likeEscape(String s) =>
      s.replaceAll('\\', '\\\\').replaceAll('%', '\\%').replaceAll('_', '\\_');

  static Future<void> deleteSession(String sessionId) async {
    final db = await _open();
    await db.delete(
      'messages',
      where: 'session_id = ?',
      whereArgs: [sessionId],
    );
    await db.delete(
      'sessions',
      where: 'session_id = ?',
      whereArgs: [sessionId],
    );
  }
}
