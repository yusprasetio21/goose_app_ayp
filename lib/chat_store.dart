import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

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

  static Future<Database> _open() async {
    if (_db != null) return _db!;
    final dir = await getDatabasesPath();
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
