import 'dart:async';
import 'dart:convert';

import 'package:web_socket_channel/io.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

/// Minimal ACP (Agent Client Protocol) client over WebSocket / JSON-RPC 2.0.
///
/// goose exposes ACP via `goose serve` at ws(s)://host[:port]/acp
/// (auth: `token` query param or X-Secret-Key header).
/// Standard ACP methods used here (JSON-RPC 2.0):
///   initialize, session/new, session/prompt, session/update (notif),
///   session/request_permission (server->client), session/load,
///   session/list, session/cancel.
///
/// Model switching (implemented over ACP `session/set_config_option`,
/// configId "model", supported by goose >= ~1.30):
///   session/new response contains `configOptions` with a `model` entry
///   (type select) whose `options` = daftar model provider aktif, dan
///   `currentValue` = model yang sedang dipakai sesi. Setting value baru =
///   ganti model TANPA restart app / sesi, berlaku untuk prompt berikutnya.
///
/// Also: goose custom methods `_goose/unstable/*` (defaults/read, defaults/save)
/// are used for provider/model info in settings.

class AcpToolCall {
  AcpToolCall({
    required this.toolCallId,
    this.title,
    this.name,
    this.kind,
    this.status = 'pending',
  });

  final String toolCallId;
  String? title;
  String? name;
  String? kind;
  String status;

  factory AcpToolCall.fromUpdate(Map<String, dynamic> u) => AcpToolCall(
    toolCallId: (u['toolCallId'] ?? '').toString(),
    title: u['title']?.toString(),
    name: u['name']?.toString(),
    kind: u['kind']?.toString(),
    status: (u['status'] ?? 'pending').toString(),
  );
}

class AcpPermissionOption {
  AcpPermissionOption({
    required this.optionId,
    required this.name,
    required this.kind,
  });
  final String optionId;
  final String name;
  final String kind;
}

class AcpPermissionRequest {
  AcpPermissionRequest({
    required this.rpcId,
    required this.options,
    this.toolCallId,
    this.toolTitle,
    this.toolKind,
  });

  final dynamic rpcId;
  final String? toolCallId;
  final String? toolTitle;
  final String? toolKind;
  final List<AcpPermissionOption> options;
}

class AcpSessionInfo {
  AcpSessionInfo({
    required this.sessionId,
    required this.cwd,
    this.title,
    this.updatedAt,
  });

  final String sessionId;
  final String cwd;
  final String? title;
  final String? updatedAt;

  factory AcpSessionInfo.fromJson(Map<String, dynamic> j) => AcpSessionInfo(
    sessionId: (j['sessionId'] ?? '').toString(),
    cwd: (j['cwd'] ?? '').toString(),
    title: j['title']?.toString(),
    updatedAt: j['updatedAt']?.toString(),
  );
}

/// One model entry from a session `configOptions` (provider inventory).
class AcpModelOption {
  AcpModelOption({required this.value, required this.name});
  final String value;
  final String name;
}

/// All model-relevant info extracted from ACP `session/new`.
class AcpSessionContext {
  AcpSessionContext({
    required this.sessionId,
    this.provider = '',
    this.currentModel = '',
    this.models = const [],
  });

  final String sessionId;

  /// Provider aktif sesi (e.g. 'custom_ddk').
  final String provider;

  /// Model yang sedang dipakai sesi.
  final String currentModel;

  /// Daftar model dari inventory provider aktif.
  final List<AcpModelOption> models;
}

class AcpException implements Exception {
  AcpException(this.message);
  final String message;

  @override
  String toString() => message;
}

class AcpClient {
  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  int _nextId = 1;
  final Map<int, Completer<dynamic>> _pending = {};

  /// Filled from the `initialize` response.
  Map<String, dynamic>? agentCapabilities;

  /// Model info cache dari sesi aktif (dibuat saat _connectAndResume / new bg).
  AcpSessionContext? activeContext;

  void Function(String sessionId, String delta)? onAgentText;
  void Function(String sessionId, String delta)? onAgentThought;
  void Function(String sessionId, String delta)? onUserMessageChunk;
  void Function(String sessionId, AcpToolCall call)? onToolCall;
  void Function(AcpPermissionRequest req)? onPermissionRequest;
  void Function(String message, {bool isError})? onLog;
  void Function()? onDisconnected;
  void Function(AcpSessionContext ctx)? onModelsDiscovered;

  bool get isConnected => _channel != null;

  bool get supportsLoadSession => agentCapabilities?['loadSession'] == true;

  bool get supportsSessionList {
    final caps = agentCapabilities?['sessionCapabilities'];
    return caps is Map && caps['list'] != null;
  }

  /// Convert a user-entered base URL into a websocket URL for the ACP endpoint.
  /// e.g. `https://foo.trycloudflare.com` -> `wss://foo.trycloudflare.com/acp?token=...`
  static String buildSocketUrl(String baseUrl, {String? token}) {
    var u = baseUrl.trim();
    if (u.isEmpty) throw AcpException('URL server masih kosong');
    if (!u.startsWith('http://') &&
        !u.startsWith('https://') &&
        !u.startsWith('ws://') &&
        !u.startsWith('wss://')) {
      u = 'https://$u';
    }
    if (u.startsWith('https://')) u = 'wss://${u.substring(8)}';
    if (u.startsWith('http://')) u = 'ws://${u.substring(7)}';
    while (u.endsWith('/')) {
      u = u.substring(0, u.length - 1);
    }
    if (!u.endsWith('/acp')) u = '$u/acp';
    final t = token?.trim() ?? '';
    if (t.isNotEmpty) {
      u = '$u?token=${Uri.encodeQueryComponent(t)}';
    }
    return u;
  }

  Future<void> connect(String socketUrl) async {
    await disconnect();
    // IOWebSocketChannel (dart:io) dengan keepalive:
    // - pingInterval 25 dtk: WS ping berkala -> koneksi idle TIDAK dibunuh
    //   Cloudflare/proxy (penyebab "konek tapi text tidak tampil": koneksi
    //   mati diam-diam saat user mengetik, prompt terkirim ke koneksi mati),
    //   plus koneksi mati terdeteksi < 1 menit.
    // - connectTimeout 20 dtk: gagal cepat saat host salah / tunnel mati
    //   (dulu: menggantung lalu error 'Koneksi terputus' yang menyesatkan).
    final channel = IOWebSocketChannel.connect(
      Uri.parse(socketUrl),
      pingInterval: const Duration(seconds: 25),
      connectTimeout: const Duration(seconds: 20),
    );
    // `ready` menunggu handshake selesai; tanpa ini connect() dianggap sukses
    // walau server tidak terjangkau dan error baru muncul di initialize().
    await channel.ready;
    _channel = channel;
    _sub = channel.stream.listen(
      _onData,
      onError: (Object e) {
        onLog?.call('Koneksi error: $e', isError: true);
        _cleanup();
      },
      onDone: () {
        final code = channel.closeCode;
        final reason = channel.closeReason ?? '';
        onLog?.call(
          'Koneksi tertutup oleh server'
          '${code != null ? ' (code $code${reason.isNotEmpty ? ': $reason' : ''})' : ''}',
        );
        _cleanup();
      },
    );
  }

  Future<void> disconnect() async {
    final ch = _channel;
    _cleanup();
    try {
      await ch?.sink.close();
    } catch (_) {}
  }

  void _cleanup() {
    _sub?.cancel();
    _sub = null;
    _channel = null;
    agentCapabilities = null;
    for (final c in _pending.values) {
      if (!c.isCompleted) c.completeError(AcpException('Koneksi terputus'));
    }
    _pending.clear();
    onDisconnected?.call();
  }

  void _send(Map<String, dynamic> msg) {
    final ch = _channel;
    if (ch == null) throw AcpException('Belum terhubung ke server');
    ch.sink.add(jsonEncode(msg));
  }

  Future<dynamic> _request(String method, [Map<String, dynamic>? params]) {
    final id = _nextId++;
    final c = Completer<dynamic>();
    _pending[id] = c;
    _send({
      'jsonrpc': '2.0',
      'id': id,
      'method': method,
      if (params != null) 'params': params,
    });
    return c.future;
  }

  void _notify(String method, Map<String, dynamic> params) {
    _send({'jsonrpc': '2.0', 'method': method, 'params': params});
  }

  void _onData(dynamic data) {
    dynamic msg;
    try {
      msg = jsonDecode(data as String);
    } catch (_) {
      return;
    }
    if (msg is! Map<String, dynamic>) return;

    final hasMethod = msg.containsKey('method');
    final hasId = msg.containsKey('id');

    if (!hasMethod && hasId) {
      // Response to one of our requests.
      final rawId = msg['id'];
      final id = rawId is int ? rawId : int.tryParse('$rawId');
      final c = _pending.remove(id);
      if (c == null) return;
      if (msg.containsKey('error')) {
        final err = msg['error'];
        if (!c.isCompleted) {
          c.completeError(
            AcpException('${err is Map ? err['message'] ?? err : err}'),
          );
        }
      } else if (!c.isCompleted) {
        c.complete(msg['result']);
      }
    } else if (hasMethod && hasId) {
      _onServerRequest(msg);
    } else if (hasMethod) {
      _onNotification(msg);
    }
  }

  void _onServerRequest(Map<String, dynamic> msg) {
    final method = msg['method'] as String;
    final id = msg['id'];
    if (method == 'session/request_permission') {
      final params =
          (msg['params'] ?? <String, dynamic>{}) as Map<String, dynamic>;
      final toolCall =
          (params['toolCall'] ?? <String, dynamic>{}) as Map<String, dynamic>;
      final rawOpts = (params['options'] as List?) ?? const [];
      final req = AcpPermissionRequest(
        rpcId: id,
        toolCallId: toolCall['toolCallId']?.toString(),
        toolTitle: toolCall['title']?.toString(),
        toolKind: toolCall['kind']?.toString(),
        options: rawOpts
            .whereType<Map<String, dynamic>>()
            .map(
              (o) => AcpPermissionOption(
                optionId: (o['optionId'] ?? '').toString(),
                name: (o['name'] ?? o['optionId'] ?? '').toString(),
                kind: (o['kind'] ?? '').toString(),
              ),
            )
            .toList(),
      );
      onPermissionRequest?.call(req);
    } else {
      // This phone client does not implement fs/*, terminal/*, etc.
      _send({
        'jsonrpc': '2.0',
        'id': id,
        'error': {
          'code': -32601,
          'message': 'Client tidak mendukung method: $method',
        },
      });
    }
  }

  /// Response to a `session/request_permission` initiated by the agent.
  /// Pass `null` to cancel.
  void respondPermission(AcpPermissionRequest req, String? optionId) {
    _send({
      'jsonrpc': '2.0',
      'id': req.rpcId,
      'result': {
        'outcome': optionId == null
            ? {'outcome': 'cancelled'}
            : {'outcome': 'selected', 'optionId': optionId},
      },
    });
  }

  void _onNotification(Map<String, dynamic> msg) {
    if (msg['method'] != 'session/update') return;
    final params =
        (msg['params'] ?? <String, dynamic>{}) as Map<String, dynamic>;
    final sessionId = params['sessionId']?.toString() ?? '';
    final update =
        (params['update'] ?? <String, dynamic>{}) as Map<String, dynamic>;
    switch (update['sessionUpdate']) {
      case 'agent_message_chunk':
        final text = _contentText(update['content']);
        if (text.isNotEmpty) onAgentText?.call(sessionId, text);
        break;
      case 'agent_thought_chunk':
        final text = _contentText(update['content']);
        if (text.isNotEmpty) onAgentThought?.call(sessionId, text);
        break;
      case 'user_message_chunk':
        final text = _contentText(update['content']);
        if (text.isNotEmpty) onUserMessageChunk?.call(sessionId, text);
        break;
      case 'config_option_update':
        // Server memberi tahu opsi sesi berubah (mis. model digantisession).
        final opts = update['configOptions'];
        _absorbContext(sessionId, opts);
        break;
      case 'tool_call':
      case 'tool_call_update':
        onToolCall?.call(sessionId, AcpToolCall.fromUpdate(update));
        break;
      default:
        break;
    }
  }

  static String _contentText(dynamic content) {
    if (content is Map && content['text'] != null)
      return content['text'].toString();
    if (content is List) {
      return content.map(_contentText).where((s) => s.isNotEmpty).join();
    }
    return '';
  }

  // ----- Config-options (model) handling -----

  /// Dari respons session/new (atau config_option_update), ekstrak provider,
  /// model aktif, dan daftar model. Dipanggil juga saat sinkronisasi/bgCreate.
  void _absorbContext(String sessionId, dynamic configOptions) {
    if (configOptions is! List) return;
    String provider = '';
    String currentModel = '';
    final models = <AcpModelOption>[];
    for (final raw in configOptions) {
      if (raw is! Map) continue;
      final id = raw['id']?.toString() ?? '';
      final values = <AcpModelOption>[];
      final rawOpts = raw['options'];
      if (rawOpts is List) {
        for (final o in rawOpts) {
          if (o is Map) {
            final v = (o['value'] ?? '').toString();
            if (v.isEmpty) continue;
            values.add(
              AcpModelOption(value: v, name: (o['name'] ?? v).toString()),
            );
          }
        }
      }
      if (id == 'model') {
        currentModel = (raw['currentValue'] ?? '').toString();
        models.addAll(values);
      } else if (id == 'provider') {
        provider = (raw['currentValue'] ?? '').toString();
      }
    }
    if (provider.isEmpty && models.isEmpty && currentModel.isEmpty) return;
    activeContext = AcpSessionContext(
      sessionId: sessionId,
      provider: provider,
      currentModel: currentModel,
      models: models,
    );
    onModelsDiscovered?.call(activeContext!);
  }

  // ----- High-level ACP calls -----

  Future<void> initialize() async {
    final res = await _request('initialize', {
      'protocolVersion': 1,
      'clientCapabilities': <String, dynamic>{},
    });
    if (res is Map) {
      final caps = res['agentCapabilities'];
      agentCapabilities = caps is Map ? caps.cast<String, dynamic>() : null;
    }
  }

  /// Buat sesi baru. [model] opsional: kalau diisi, sesi langsung dibuat
  /// dengan model tsb (via session/set_config_option) tanpa perlu restart.
  Future<String> newSession(String cwd, {String? model}) async {
    final res = await _request('session/new', {
      'cwd': cwd,
      'mcpServers': <dynamic>[],
    });
    if (res is Map) {
      _absorbContext((res['sessionId'] ?? '').toString(), res['configOptions']);
    }
    final sessionId = (res as Map)['sessionId'].toString();
    final wanted = model?.trim() ?? '';
    if (wanted.isNotEmpty) {
      await setModel(sessionId, wanted);
    }
    return sessionId;
  }

  /// Ganti model utk sesi berjalan via ACP `session/set_config_option`
  /// (configId "model") — goose terbaru mendukung ini; model baru langsung
  /// berlaku utk prompt berikutnya TANPA restart app/sesi.
  Future<String?> setModel(String sessionId, String model) async {
    final wanted = model.trim();
    if (wanted.isEmpty) return null;
    try {
      final res = await _request('session/set_config_option', {
        'sessionId': sessionId,
        'configId': 'model',
        'value': wanted,
      });
      _absorbContext(sessionId, (res is Map) ? res['configOptions'] : null);
      return null; // sukses, token langsung aktif utk prompt berikutnya
    } catch (e) {
      // Server lama belum punya session/set_config_option: caller bisa
      // fallback membuat sesi baru dengan model terpilih.
      throw AcpException('Gagal ganti model: $e');
    }
  }

  AcpSessionContext? getSessionContext([String? sessionId]) {
    final ctx = activeContext;
    if (ctx == null) return null;
    if (sessionId == null ||
        ctx.sessionId.isEmpty ||
        ctx.sessionId == sessionId) {
      return ctx;
    }
    return null;
  }

  /// Load an existing session; the agent replays history via session/update.
  Future<void> loadSession(String sessionId, String cwd) async {
    final res = await _request('session/load', {
      'sessionId': sessionId,
      'cwd': cwd,
      'mcpServers': <dynamic>[],
    });
    if (res is Map) {
      _absorbContext(sessionId, res['configOptions']);
    }
  }

  Future<List<AcpSessionInfo>> listSessions({
    String? cwd,
    String? cursor,
  }) async {
    final res = await _request('session/list', {
      if (cwd != null && cwd.isNotEmpty) 'cwd': cwd,
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
    });
    final list = (res is Map ? res['sessions'] as List? : null) ?? const [];
    return list
        .whereType<Map<String, dynamic>>()
        .map(AcpSessionInfo.fromJson)
        .toList();
  }

  /// Send a prompt; resolves when the turn finishes (stopReason).
  /// [blocks] = ACP content blocks: teks `{'type':'text','text':...}` dan/atau
  /// gambar `{'type':'image','data':<base64>,'mimeType':'image/png'}`.
  /// Streaming output arrives via onAgentText / onToolCall.
  Future<String> prompt(
    String sessionId,
    List<Map<String, dynamic>> blocks,
  ) async {
    final res = await _request('session/prompt', {
      'sessionId': sessionId,
      'prompt': blocks,
    });
    return res is Map ? (res['stopReason']?.toString() ?? '') : '';
  }

  void cancel(String sessionId) =>
      _notify('session/cancel', {'sessionId': sessionId});

  Future<void> deleteSession(String sessionId) async {
    await _request('session/delete', {'sessionId': sessionId});
  }

  /// Baca isi file DI MESIN AGENT tanpa menyentuh chat (dipakai file viewer).
  ///
  /// Buat sesi ACP TERPISAH dari sesi chat; semua `session/update` milik sesi
  /// karantina diabaikan handler chat (sessionId != chat sessionId), dan prompt
  /// tidak pernah masuk ke `_entries`. Mengembalikan isi file (string) atau
  /// null kalau gagal. `NOT_FOUND` dikembalikan persis bila file tidak ada.
  Future<String?> readFileSilent({
    required String path,
    required String cwd,
    String? model,
  }) async {
    if (!isConnected) return null;
    final sid = await newSession(cwd, model: model);
    final buf = StringBuffer();
    final prevOnText = onAgentText;
    void capture(String sessionId, String delta) {
      if (sessionId == sid) buf.write(delta);
      prevOnText?.call(sessionId, delta);
    }

    try {
      onAgentText = capture;
      await prompt(sid, [
        {
          'type': 'text',
          'text':
              'Baca file ini di VM dan balas HANYA isi file utuh dalam SATU '
              'blok kode ``` tanpa penjelasan dan tanpa memotong isi:\n$path\n'
              'Kalau file tidak ada, balas persis: NOT_FOUND',
        },
      ]);
      final raw = buf.toString();
      return raw.trim().isEmpty ? null : raw;
    } catch (_) {
      return null;
    } finally {
      onAgentText = prevOnText;
      try {
        await deleteSession(sid);
      } catch (_) {}
    }
  }
}
