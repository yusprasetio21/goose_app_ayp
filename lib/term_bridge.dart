/// Client untuk term-bridge (terminal + SFTP ala MobaXterm).
/// Bridge = Node server di VM (C:\Users\Admin\term-bridge\term-bridge.js)
/// yang di-expose lewat Cloudflare Tunnel.
///
/// Endpoint bridge:
///   GET  /files?path=..&token=..      -> list direktori
///   GET  /download?path=..&token=..   -> stream file
///   POST /upload?path=..&token=..     -> multipart field "file"
///   POST /mkdir?path=..&token=..      -> buat folder
///   POST /delete?path=..&token=..     -> hapus file/folder
///   WS   /term?token=..&cwd=..        -> terminal interaktif
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;
import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class TermFile {
  TermFile({
    required this.name,
    required this.path,
    required this.isDir,
    required this.size,
    required this.mtime,
  });

  final String name;
  final String path;
  final bool isDir;
  final int size;
  final int mtime;

  factory TermFile.fromJson(Map<String, dynamic> j) => TermFile(
    name: (j['name'] ?? '').toString(),
    path: (j['path'] ?? '').toString(),
    isDir: j['isDir'] == true,
    size: (j['size'] is num) ? (j['size'] as num).toInt() : 0,
    mtime: (j['mtime'] is num) ? (j['mtime'] as num).toInt() : 0,
  );
}

class TermDirListing {
  TermDirListing({
    required this.dir,
    required this.parent,
    required this.items,
  });
  final String dir;
  final String? parent;
  final List<TermFile> items;
}

class TermBridge {
  TermBridge({required this.baseUrl, required this.token});

  final String baseUrl;
  final String token;

  String _u(String path, [Map<String, String>? q]) {
    final uri = Uri.parse(baseUrl);
    final qp = <String, String>{'token': token, ...?q};
    return uri.replace(path: path, queryParameters: qp).toString();
  }

  Future<bool> health() async {
    try {
      final r = await http
          .get(Uri.parse(_u('/health')))
          .timeout(const Duration(seconds: 12));
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<TermDirListing> list(String path) async {
    final r = await http
        .get(Uri.parse(_u('/files', {'path': path})))
        .timeout(const Duration(seconds: 20));
    final j = jsonDecode(r.body) as Map<String, dynamic>;
    if (j['ok'] != true) throw Exception(j['error'] ?? 'gagal list');
    final items = <TermFile>[
      for (final it in (j['items'] as List? ?? const []))
        TermFile.fromJson((it as Map).cast<String, dynamic>()),
    ];
    return TermDirListing(
      dir: (j['dir'] ?? path).toString(),
      parent: j['parent']?.toString(),
      items: items,
    );
  }

  /// Unduh file -> bytes (<= [maxBytes]); null kalau gagal.
  Future<Uint8List?> download(
    String path, {
    int maxBytes = 50 * 1024 * 1024,
  }) async {
    try {
      final r = await http
          .get(Uri.parse(_u('/download', {'path': path})))
          .timeout(const Duration(seconds: 120));
      if (r.statusCode != 200) return null;
      if (r.bodyBytes.length > maxBytes) return null;
      return r.bodyBytes;
    } catch (_) {
      return null;
    }
  }

  Future<String?> upload(
    String dirPath,
    String fileName,
    Uint8List bytes,
  ) async {
    try {
      final req = http.MultipartRequest(
        'POST',
        Uri.parse(_u('/upload', {'path': dirPath})),
      );
      req.files.add(
        http.MultipartFile.fromBytes('file', bytes, filename: fileName),
      );
      final r = await req.send().timeout(const Duration(seconds: 180));
      final body = await r.stream.bytesToString();
      if (r.statusCode != 200) return null;
      final j = jsonDecode(body) as Map<String, dynamic>;
      if (j['ok'] != true) return null;
      return (j['path'] ?? '').toString();
    } catch (_) {
      return null;
    }
  }

  Future<bool> mkdir(String path) async {
    try {
      final r = await http
          .post(Uri.parse(_u('/mkdir', {'path': path})))
          .timeout(const Duration(seconds: 20));
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  Future<bool> delete(String path) async {
    try {
      final r = await http
          .post(Uri.parse(_u('/delete', {'path': path})))
          .timeout(const Duration(seconds: 30));
      return r.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// Buka stream terminal. Mengembalikan [TermSession] yg punya:
  ///  - stream teks output (gabungan output bakal dipanggil via callback)
  ///  - sendInput(text), close()
  TermSession openTerminal({
    required String cwd,
    required void Function(String data) onOutput,
    void Function(int code)? onExit,
  }) {
    final wsUri = Uri.parse(
      _u('/term', {'cwd': cwd}),
    ).replace(scheme: baseUrl.startsWith('https') ? 'wss' : 'ws');
    final ch = IOWebSocketChannel.connect(
      wsUri,
      pingInterval: const Duration(seconds: 25),
      connectTimeout: const Duration(seconds: 20),
    );
    final sess = TermSession._(ch, onOutput, onExit);
    return sess;
  }
}

class TermSession {
  TermSession._(this._ch, this._onOutput, this._onExit) {
    _sub = _ch.stream.listen(
      (data) {
        try {
          final m = jsonDecode(data.toString()) as Map<String, dynamic>;
          if (m['type'] == 'output') _onOutput((m['data'] ?? '').toString());
          if (m['type'] == 'exit')
            _onExit?.call((m['code'] is num) ? (m['code'] as num).toInt() : 0);
        } catch (_) {
          _onOutput(data.toString());
        }
      },
      onError: (_) {},
      onDone: () {},
    );
  }

  final WebSocketChannel _ch;
  final void Function(String data) _onOutput;
  void Function(int code)? _onExit;
  StreamSubscription? _sub;

  void sendInput(String text) {
    _ch.sink.add(jsonEncode({'type': 'input', 'data': text}));
  }

  void resize(int cols, int rows) {
    _ch.sink.add(jsonEncode({'type': 'resize', 'cols': cols, 'rows': rows}));
  }

  Future<void> close() async {
    await _sub?.cancel();
    try {
      await _ch.sink.close();
    } catch (_) {}
  }
}
