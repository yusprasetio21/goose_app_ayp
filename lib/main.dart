import 'package:flutter/material.dart';

import 'acp_client.dart';
import 'settings_screen.dart';
import 'settings_store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Kalau ada widget error, tampilkan di layar — jangan layar hitam.
  ErrorWidget.builder = (details) => Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Text('Error UI:\n${details.exception}'),
        ),
      );
  runApp(const GooseMobileApp());
}

class GooseMobileApp extends StatefulWidget {
  const GooseMobileApp({super.key});

  @override
  State<GooseMobileApp> createState() => _GooseMobileAppState();
}

class _GooseMobileAppState extends State<GooseMobileApp> {
  Settings? _settings;

  @override
  void initState() {
    super.initState();
    // UI tampil dulu; settings dimuat belakangan (aman utk emulator lama).
    Settings.load().then((s) {
      if (mounted) setState(() => _settings = s);
    }).onError((Object e, StackTrace st) {
      // Prefs gagal (emulator tua dsb.) -> pakai default, jangan layar hitam.
      if (mounted) setState(() => _settings = Settings());
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF8BC34A),
      brightness: Brightness.dark,
    );
    return MaterialApp(
      title: 'Goose Mobile',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorScheme: scheme, useMaterial3: true),
      home: _settings == null
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : ChatScreen(settings: _settings!),
    );
  }
}

// ---------------------------------------------------------------------------
// Entry models for the chat list
// ---------------------------------------------------------------------------

abstract class _Entry {
  DateTime time = DateTime.now();
}

class _UserMsg extends _Entry {
  _UserMsg(this.text);
  final String text;
}

class _AssistantMsg extends _Entry {
  _AssistantMsg(this.text);
  String text;
}

class _ThoughtMsg extends _Entry {
  _ThoughtMsg(this.text);
  String text;
}

class _ToolEntry extends _Entry {
  _ToolEntry(this.call);
  AcpToolCall call;
}

class _InfoMsg extends _Entry {
  _InfoMsg(this.text, {this.isError = false});
  final String text;
  final bool isError;
}

// ---------------------------------------------------------------------------
// Chat screen
// ---------------------------------------------------------------------------

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.settings});

  final Settings settings;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final AcpClient _client = AcpClient();
  late Settings _settings;

  final List<_Entry> _entries = [];
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();

  String? _sessionId;
  bool _connecting = false;
  bool _busy = false;
  String _status = 'Belum terhubung';

  @override
  void initState() {
    super.initState();
    _settings = widget.settings;
    _client.onAgentText = _onAgentText;
    _client.onAgentThought = _onAgentThought;
    _client.onUserMessageChunk = _onUserMessageChunk;
    _client.onToolCall = _onToolCall;
    _client.onPermissionRequest = _onPermissionRequest;
    _client.onLog = (msg, {isError = false}) => _setStatus(msg, isError: isError);
    _client.onDisconnected = () {
      if (mounted) {
        setState(() {
          _status = 'Terputus — tarik ke bawah / tekan ikon untuk sambung ulang';
        });
      }
    };
    // PENTING: initState berjalan di tengah build pertama. Memanggil
    // Navigator.push / setState langsung dari sini (mis. buka layar settings
    // saat server kosong) merusak pipeline frame pertama di release mode
    // -> layar hitam tanpa crash. Selalu tunda sampai frame pertama selesai.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _connectAndResume();
    });
  }

  @override
  void dispose() {
    _input.dispose();
    _scroll.dispose();
    _client.disconnect();
    super.dispose();
  }

  void _setStatus(String s, {bool isError = false}) {
    if (!mounted) return;
    setState(() => _status = s);
    if (isError) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s), backgroundColor: Theme.of(context).colorScheme.error),
      );
    }
  }

  void _scrollToBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  Future<void> _connectAndResume() async {
    if (_settings.serverUrl.trim().isEmpty) {
      _setStatus('Server belum diatur — buka ⚙ untuk mengisi host/token');
      await _openSettings();
      return;
    }
    setState(() {
      _connecting = true;
      _status = 'Menyambung...';
    });
    try {
      await _client.connect(
        AcpClient.buildSocketUrl(_settings.serverUrl, token: _settings.token),
      );
      await _client.initialize();
      final caps = <String>[];
      if (_client.supportsLoadSession) caps.add('resume');
      if (_client.supportsSessionList) caps.add('riwayat');
      _setStatus('Terhubung ✓  [${caps.join(", ")}]');

      final last = _settings.lastSessionId;
      if (last.isNotEmpty && _client.supportsLoadSession) {
        try {
          await _client.loadSession(last, _settings.cwd);
          setState(() => _sessionId = last);
          _setStatus('Terhubung ✓ — sesi terakhir dimuat');
        } catch (_) {
          // session may no longer exist; start fresh
        }
      }
    } catch (e) {
      _setStatus('Gagal: $e', isError: true);
    } finally {
      if (mounted) setState(() => _connecting = false);
    }
  }

  Future<void> _reconnect() async {
    await _client.disconnect();
    await _connectAndResume();
  }

  void _newChat() {
    setState(() {
      _sessionId = null;
      _entries.clear();
      _status = 'Sesi baru — tulis prompt pertama';
    });
  }

  void _onAgentText(String sessionId, String delta) {
    if (_sessionId == null) _sessionId = sessionId;
    if (sessionId != _sessionId) return; // update dari sesi lain, abaikan dulu
    if (_entries.isNotEmpty && _entries.last is _AssistantMsg) {
      (_entries.last as _AssistantMsg).text += delta;
    } else {
      _entries.add(_AssistantMsg(delta));
    }
    setState(() {});
    _scrollToBottom();
  }

  void _onAgentThought(String sessionId, String delta) {
    if (_sessionId == null) _sessionId = sessionId;
    if (sessionId != _sessionId) return;
    if (_entries.isNotEmpty && _entries.last is _ThoughtMsg) {
      (_entries.last as _ThoughtMsg).text += delta;
    } else {
      _entries.add(_ThoughtMsg(delta));
    }
    setState(() {});
    _scrollToBottom();
  }

  void _onUserMessageChunk(String sessionId, String delta) {
    // Dipakai saat replay history (session/load).
    if (_entries.isNotEmpty && _entries.last is _UserMsg) {
      final last = _entries.last as _UserMsg;
      _entries[_entries.length - 1] = _UserMsg(last.text + delta);
    } else {
      _entries.add(_UserMsg(delta));
    }
    setState(() {});
    _scrollToBottom();
  }

  void _onToolCall(String sessionId, AcpToolCall call) {
    if (_sessionId == null) _sessionId = sessionId;
    if (sessionId != _sessionId) return;
    final idx = _entries.indexWhere(
      (e) => e is _ToolEntry && e.call.toolCallId == call.toolCallId,
    );
    if (idx >= 0) {
      (_entries[idx] as _ToolEntry).call = call;
    } else {
      _entries.add(_ToolEntry(call));
    }
    setState(() {});
    _scrollToBottom();
  }

  Future<void> _onPermissionRequest(AcpPermissionRequest req) async {
    if (!mounted) {
      _client.respondPermission(req, null);
      return;
    }
    final optionId = await showDialog<String>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        title: const Text('goose minta izin'),
        content: Text(
          req.toolTitle ?? (req.toolKind != null ? 'Operasi: ${req.toolKind}' : 'Operasi tool'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Tolak (cancel)'),
          ),
          ...req.options.map(
            (o) => FilledButton(
              onPressed: () => Navigator.pop(ctx, o.optionId),
              child: Text(o.name),
            ),
          ),
        ],
      ),
    );
    _client.respondPermission(req, optionId);
  }

  Future<void> _send() async {
    final text = _input.text.trim();
    if (text.isEmpty || _busy || _connecting) return;
    _input.clear();

    setState(() {
      _entries.add(_UserMsg(text));
      _busy = true;
    });
    _scrollToBottom();

    try {
      if (!_client.isConnected) {
        await _reconnect();
      }
      _sessionId ??= await _client.newSession(_settings.cwd);
      _settings.lastSessionId = _sessionId!;
      await _settings.save();

      final stop = await _client.prompt(_sessionId!, text);
      _setStatus('Turn selesai ($stop)');
    } on AcpException catch (e) {
      _setStatus(e.message, isError: true);
      _entries.add(_InfoMsg('⚠ ${e.message}', isError: true));
    } catch (e) {
      _setStatus('Error: $e', isError: true);
      _entries.add(_InfoMsg('⚠ $e', isError: true));
    } finally {
      if (mounted) setState(() => _busy = false);
      _scrollToBottom();
    }
  }

  void _stop() {
    if (_sessionId != null) {
      _client.cancel(_sessionId!);
      _setStatus('Meminta stop...');
    }
  }

  Future<void> _openSessions() async {
    if (!_client.isConnected) {
      _setStatus('Belum terhubung', isError: true);
      return;
    }
    if (!_client.supportsSessionList) {
      _setStatus('Server tidak mendukung session/list (capability tidak diiklankan)',
          isError: true);
      return;
    }
    List<AcpSessionInfo> sessions = [];
    try {
      sessions = await _client.listSessions(cwd: _settings.cwd);
    } catch (e) {
      _setStatus('Gagal ambil riwayat: $e', isError: true);
      return;
    }
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (ctx) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.all(16),
              child: Text('Riwayat sesi (${sessions.length})',
                  style: Theme.of(ctx).textTheme.titleMedium),
            ),
            if (sessions.isEmpty)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('Belum ada sesi di server.'),
              ),
            ...sessions.map((s) => ListTile(
                  leading: const Icon(Icons.forum_outlined),
                  title: Text(s.title ?? s.sessionId),
                  subtitle: Text(s.updatedAt ?? s.cwd),
                  onTap: () => Navigator.pop(ctx, s),
                )),
          ],
        ),
      ),
    );
  }

  Future<void> _openSettings() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => SettingsScreen(settings: _settings)),
    );
    if (saved == true) {
      await _reconnect();
    }
  }

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  Color _statusColor() {
    if (_client.isConnected) return Colors.greenAccent;
    if (_connecting) return Colors.orangeAccent;
    return Colors.redAccent;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.circle, size: 10, color: _statusColor()),
            const SizedBox(width: 8),
            Flexible(child: Text('Goose Mobile', overflow: TextOverflow.ellipsis)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Sambung ulang',
            onPressed: _connecting ? null : _reconnect,
            icon: const Icon(Icons.sync),
          ),
          IconButton(
            tooltip: 'Riwayat sesi',
            onPressed: _openSessions,
            icon: const Icon(Icons.history),
          ),
          IconButton(
            tooltip: 'Sesi baru',
            onPressed: _newChat,
            icon: const Icon(Icons.add_comment_outlined),
          ),
          IconButton(
            tooltip: 'Pengaturan',
            onPressed: _openSettings,
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: Column(
        children: [
          Material(
            color: theme.colorScheme.surfaceContainerHighest,
            child: SizedBox(
              width: double.infinity,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Text(_status, style: theme.textTheme.bodySmall),
              ),
            ),
          ),
          Expanded(
            child: _entries.isEmpty
                ? Center(
                    child: Text(
                      _sessionId == null
                          ? 'Mulai chat dengan goose 🦆\nSemua dieksekusi di server VM kamu.'
                          : 'Memuat sesi...',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium,
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.all(12),
                    itemCount: _entries.length,
                    itemBuilder: (context, i) => _buildEntry(_entries[i]),
                  ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _input,
                      minLines: 1,
                      maxLines: 5,
                      enabled: !_connecting,
                      decoration: const InputDecoration(
                        hintText: 'Prompt untuk goose...',
                        border: OutlineInputBorder(),
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      ),
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  _busy
                      ? IconButton.filled(
                          tooltip: 'Stop',
                          onPressed: _stop,
                          icon: const Icon(Icons.stop),
                        )
                      : IconButton.filled(
                          tooltip: 'Kirim',
                          onPressed: _connecting ? null : _send,
                          icon: const Icon(Icons.send),
                        ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEntry(_Entry e) {
    final theme = Theme.of(context);
    if (e is _UserMsg) {
      return Align(
        alignment: Alignment.centerRight,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          constraints: const BoxConstraints(maxWidth: 320),
          decoration: BoxDecoration(
            color: theme.colorScheme.primaryContainer,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Text(e.text),
        ),
      );
    }
    if (e is _AssistantMsg) {
      return Align(
        alignment: Alignment.centerLeft,
        child: Container(
          margin: const EdgeInsets.symmetric(vertical: 4),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          constraints: const BoxConstraints(maxWidth: 340),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest,
            borderRadius: BorderRadius.circular(16),
          ),
          child: SelectableText(e.text),
        ),
      );
    }
    if (e is _ThoughtMsg) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Theme(
          data: theme.copyWith(dividerColor: Colors.transparent),
          child: ExpansionTile(
            tilePadding: const EdgeInsets.symmetric(horizontal: 8),
            childrenPadding: const EdgeInsets.only(left: 16, right: 16, bottom: 8),
            leading: const Icon(Icons.psychology_outlined, size: 18),
            title: Text('berpikir...', style: theme.textTheme.bodySmall),
            children: [SelectableText(e.text, style: theme.textTheme.bodySmall)],
          ),
        ),
      );
    }
    if (e is _ToolEntry) {
      final c = e.call;
      final icon = switch (c.status) {
        'completed' => Icons.check_circle,
        'failed' || 'canceled' || 'cancelled' => Icons.error_outline,
        _ => Icons.sync,
      };
      final color = switch (c.status) {
        'completed' => Colors.greenAccent,
        'failed' || 'canceled' || 'cancelled' => Colors.redAccent,
        _ => Colors.orangeAccent,
      };
      return Container(
        margin: const EdgeInsets.symmetric(vertical: 2),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          border: Border.all(color: theme.dividerColor),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                c.title ?? c.name ?? c.toolCallId,
                style: theme.textTheme.bodySmall,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 6),
            Text('· ${c.status}', style: theme.textTheme.labelSmall),
          ],
        ),
      );
    }
    if (e is _InfoMsg) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Text(
          e.text,
          style: theme.textTheme.bodySmall?.copyWith(
            color: e.isError ? theme.colorScheme.error : theme.hintColor,
          ),
        ),
      );
    }
    return const SizedBox.shrink();
  }
}
