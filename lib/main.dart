import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/gestures.dart' show PointerScrollEvent;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'clipboard_image.dart';
import 'package:pasteboard/pasteboard.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'acp_client.dart';
import 'chat_store.dart';
import 'code_highlight.dart';
import 'content_viewer.dart';
import 'default_config.dart';
import 'file_viewer.dart';
import 'mermaid_viewer.dart';
import 'ppt_deck.dart';
import 'ppt_html.dart';
import 'ppt_studio.dart';
import 'ui_repl.dart';
import 'ui_repl_store.dart';
import 'ui_repl_studio.dart';
import 'ppt_themes.dart';
import 'plugin_registry.dart';
import 'plugin_screen.dart';
import 'scheduler_screen.dart';
import 'terminal_page.dart';
import 'settings_screen.dart';
import 'settings_store.dart';
import 'update_checker.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  // Kalau ada widget error, tampilkan di layar â€” jangan layar hitam.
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
    Settings.load()
        .then((s) {
          if (mounted) setState(() => _settings = s);
        })
        .onError((Object e, StackTrace st) {
          // Prefs gagal (emulator tua dsb.) -> pakai default, jangan layar hitam.
          if (mounted) setState(() => _settings = Settings());
        });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = ColorScheme.fromSeed(
      seedColor: const Color(0xFF7CB342),
      brightness: Brightness.dark,
      surface: const Color(0xFF111417),
    );
    // Desktop (Windows/macOS/Linux): pakai Inter (font Antigravity) supaya
    // simpel, elegan, nyaman dibaca di menu maupun chat. Mobile tetap pakai
    // font sistem (tidak diubah).
    final isDesktop =
        !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

    return MaterialApp(
      title: 'Goose Aye',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: scheme,
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF0F1214),
        fontFamily: isDesktop ? 'Inter' : null,
        fontFamilyFallback: isDesktop
            ? const ['Segoe UI', 'Roboto', 'Arial']
            : null,
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF111417),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
        ),
        snackBarTheme: const SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
        ),
      ),
      // Zoom font (Ctrl/Cmd +/-/0) â€” desktop only. Mobile tidak lewat jalur
      // ini, jadi tampilan & perilaku di HP 100% tidak berubah.
      builder: (context, child) {
        if (!kIsWeb && (Platform.isWindows || Platform.isMacOS)) {
          return _DesktopFontZoom(child: child!);
        }
        return child!;
      },
      home: _settings == null
          ? const Scaffold(body: Center(child: CircularProgressIndicator()))
          : ChatScreen(settings: _settings!),
    );
  }
}

// ---------------------------------------------------------------------------
// Entry models for the chat list
// ---------------------------------------------------------------------------

/// Zoom font via keyboard â€” desktop only (Windows/macOS).
/// Ctrl/Cmd + `=`/`+`: perbesar, Ctrl/Cmd + `-`: perkecil, Ctrl/Cmd + `0`: reset.
/// Skala dipersist di SharedPreferences (key `fontScale`) dan hanya dibaca
/// lewat jalur desktop, sehingga mobile tidak terpengaruh.
class _DesktopFontZoom extends StatefulWidget {
  const _DesktopFontZoom({required this.child});

  final Widget child;

  @override
  State<_DesktopFontZoom> createState() => _DesktopFontZoomState();
}

class _DesktopFontZoomState extends State<_DesktopFontZoom> {
  static const double _min = 0.6;
  static const double _max = 2.5;
  static const double _step = 1.1;

  double _scale = 1.0;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    SharedPreferences.getInstance().then((p) {
      if (!mounted) return;
      double s = p.getDouble('fontScale') ?? 1.0;
      if (s < _min) s = _min;
      if (s > _max) s = _max;
      setState(() {
        _scale = s;
        _loaded = true;
      });
    });
  }

  void _apply(double scale) {
    double next = scale;
    if (next < _min) next = _min;
    if (next > _max) next = _max;
    if (next == _scale) return;
    setState(() => _scale = next);
    SharedPreferences.getInstance().then(
      (p) => p.setDouble('fontScale', _scale),
    );
  }

  void _zoomIn() => _apply(_scale * _step);
  void _zoomOut() => _apply(_scale / _step);
  void _zoomReset() => _apply(1.0);

  @override
  Widget build(BuildContext context) {
    // Daftarkan varian Ctrl (Windows) dan Cmd (macOS) sekaligus,
    // plus tombol numpad dan '=' dengan Shift (untuk mengetik '+').
    final bindings = <ShortcutActivator, VoidCallback>{
      for (final primary in {true, false}) ...{
        SingleActivator(
          LogicalKeyboardKey.equal,
          control: primary,
          meta: !primary,
        ): _zoomIn,
        SingleActivator(
          LogicalKeyboardKey.equal,
          control: primary,
          meta: !primary,
          shift: true,
        ): _zoomIn,
        SingleActivator(
          LogicalKeyboardKey.add,
          control: primary,
          meta: !primary,
        ): _zoomIn,
        SingleActivator(
          LogicalKeyboardKey.minus,
          control: primary,
          meta: !primary,
        ): _zoomOut,
        SingleActivator(
          LogicalKeyboardKey.numpadSubtract,
          control: primary,
          meta: !primary,
        ): _zoomOut,
        SingleActivator(
          LogicalKeyboardKey.digit0,
          control: primary,
          meta: !primary,
        ): _zoomReset,
      },
    };

    final mq = MediaQuery.of(context);
    return CallbackShortcuts(
      bindings: bindings,
      child: MediaQuery(
        data: mq.copyWith(
          textScaler: _loaded ? TextScaler.linear(_scale) : mq.textScaler,
        ),
        child: widget.child,
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Extension picker: daftar built-in extension goose (sumber: docs resmi)
// ---------------------------------------------------------------------------

class _ExtInfo {
  const _ExtInfo(
    this.id,
    this.name,
    this.desc, {
    this.platform = false,
    this.defaultOn = false,
  });
  final String id;
  final String name;
  final String desc;
  final bool platform;
  final bool defaultOn;
}

const _builtinExts = <_ExtInfo>[
  _ExtInfo(
    'developer',
    'Developer',
    'Tool development umum: file & shell',
    defaultOn: true,
  ),
  _ExtInfo(
    'computercontroller',
    'Computer Controller',
    'Webscraping, cache file, otomasi',
  ),
  _ExtInfo('memory', 'Memory', 'Goose mengingat preferensimu'),
  _ExtInfo('tutorial', 'Tutorial', 'Tutorial interaktif goose'),
  _ExtInfo(
    'autovisualiser',
    'Auto Visualiser',
    'Visualisasi data otomatis di chat',
  ),
  _ExtInfo(
    'analyze',
    'Analyze',
    'Analisis struktur kode & call graph',
    platform: true,
    defaultOn: true,
  ),
  _ExtInfo('apps', 'Apps', 'Buat & jalankan app HTML mini', platform: true),
  _ExtInfo(
    'chatrecall',
    'Chat Recall',
    'Cari isi chat di semua riwayat sesi',
    platform: true,
  ),
  _ExtInfo(
    'codemode',
    'Code Mode',
    'Eksekusi JS untuk tool calling',
    platform: true,
  ),
  _ExtInfo(
    'extensionmanager',
    'Extension Manager',
    'Kelola extension saat sesi jalan',
    platform: true,
    defaultOn: true,
  ),
  _ExtInfo(
    'skills',
    'Skills',
    'Muat instruksi skill',
    platform: true,
    defaultOn: true,
  ),
  _ExtInfo(
    'summon',
    'Summon',
    'Subagent & sumber pengetahuan',
    platform: true,
    defaultOn: true,
  ),
  _ExtInfo('todo', 'Todo', 'Task list & progres lintas sesi', platform: true),
  _ExtInfo(
    'topofmind',
    'Top of Mind',
    'Instruksi persisten tiap giliran',
    platform: true,
  ),
];

/// Bottom sheet pemilih extension (ala goose Desktop).
/// State toggle disimpan lokal di sheet + mirror di ChatScreen._extEnabled.
class _ExtensionSheet extends StatefulWidget {
  const _ExtensionSheet({required this.enabled, required this.onToggle});

  final Map<String, bool> enabled;
  final void Function(_ExtInfo ext, bool on) onToggle;

  @override
  State<_ExtensionSheet> createState() => _ExtensionSheetState();
}

class _ExtensionSheetState extends State<_ExtensionSheet> {
  late final Map<String, bool> _state = Map.of(widget.enabled);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.75,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Row(
                children: [
                  const Icon(Icons.extension_rounded, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Extension',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 4),
              child: Text(
                'Toggle dikirim ke agent (via Extension Manager) dan berlaku '
                'untuk sesi berjalan. Default permanen diatur di VM.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            const Divider(height: 12),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final platform in {false, true}) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 2),
                      child: Text(
                        platform ? 'PLATFORM' : 'BAWAAN',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.primary,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.8,
                        ),
                      ),
                    ),
                    for (final e in _builtinExts.where(
                      (x) => x.platform == platform,
                    ))
                      SwitchListTile(
                        value: _state[e.id] ?? e.defaultOn,
                        onChanged: (v) {
                          setState(() => _state[e.id] = v);
                          widget.onToggle(e, v);
                        },
                        title: Text(e.name),
                        subtitle: Text(
                          e.desc,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

abstract class _Entry {
  DateTime time = DateTime.now();
  // Sudah tersimpan di DB lokal (mencegah duplikat saat persist ulang).
  bool saved = false;
  // id baris DB asal (untuk pagination riwayat ke belakang).
  int? dbId;
}

class _Attachment {
  _Attachment({
    required this.name,
    required this.path,
    required this.mime,
    this.bytes,
    this.isImage = false,
  });
  final String name;
  final String path;
  final String mime;
  final Uint8List? bytes;
  final bool isImage;
  String get ext =>
      name.contains('.') ? name.split('.').last.toLowerCase() : '';
}

class _UserMsg extends _Entry {
  _UserMsg(this.text, {this.attachments = const []});
  final String text;
  final List<_Attachment> attachments;
}

class _AssistantMsg extends _Entry {
  _AssistantMsg(this.text);
  String text;
  bool expanded =
      true; // jawaban Goose langsung tampil streaming (ala DeepSeek)
  bool userToggled = false; // jangan auto-buka kalau user atur sendiri
}

class _ThoughtMsg extends _Entry {
  _ThoughtMsg(this.text);
  String text;
  bool expanded = false;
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

/// Prompt yang menunggu gilirannya (dikirim saat turn sebelumnya selesai).
class _QueuedPrompt {
  _QueuedPrompt(this.text, this.attachments);
  final String text;
  final List<_Attachment> attachments;
}

// ---------------------------------------------------------------------------
// Chat screen
// ---------------------------------------------------------------------------

class _SidebarSession {
  const _SidebarSession({
    required this.id,
    required this.title,
    required this.updatedAt,
  });
  final String id;
  final String title;
  final int updatedAt;
}

class ChatScreen extends StatefulWidget {
  const ChatScreen({super.key, required this.settings});

  final Settings settings;

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> with WidgetsBindingObserver {
  final AcpClient _client = AcpClient();
  late Settings _settings;

  final List<_Entry> _entries = [];

  /// State toggle extension (dari top-bar). Default mengikuti _builtinExts;
  /// perubahan dikirim ke agent via Extension Manager.
  final Map<String, bool> _extEnabled = {};
  final TextEditingController _input = TextEditingController();
  final ScrollController _scroll = ScrollController();

  String? _sessionId;
  // Sesi yang sudah ditinggalkan lewat "Sesi baru" - stream-nya diabaikan
  // supaya tidak bocor/menimpa chat yang baru.
  final Set<String> _archivedSessions = {};
  bool _connecting = false;
  bool _busy = false;

  /// Antrian prompt masuk saat turn masih berjalan (auto-kirim setelah turn).
  final List<_QueuedPrompt> _promptQueue = [];
  String _status = 'Belum terhubung';
  bool _statusVisible = true;
  bool _statusIsError = false;
  Timer? _statusTimer;

  final ImagePicker _picker = ImagePicker();
  final List<_Attachment> _attachments = [];
  final FocusNode _inputFocus = FocusNode();
  bool _dragging = false;

  // --- Daftar sesi di sidebar desktop (dari SQLite lokal) ---
  List<_SidebarSession> _sidebarSessions = const [];
  String _sidebarQuery = '';
  final TextEditingController _sidebarSearchCtrl = TextEditingController();

  // --- Panel inline di area konten chat (desktop) -------------------------
  // Menu sidebar (Plugin, Scheduler, Presentasi, UI Replication, Pengaturan,
  // Riwayat Sesi, Cari di chat) tampil DI AREA KONTEN (sidebar tetap
  // terlihat). Nilai null = tampilan chat biasa.
  String? _panel;

  /// Sesi yang baru ditinggalkan lewat Sesi Baru: update telat dari sesi ini
  /// tidak boleh "mengadopsi" _sessionId yang masih null.
  String? _staleSessionId;
  String _panelSearch = '';
  String _panelHistoryQuery = '';
  final TextEditingController _panelSearchCtrl = TextEditingController();
  final TextEditingController _panelHistoryCtrl = TextEditingController();

  void _openPanel(String name) {
    if (_panel == name) {
      setState(() => _panel = null);
      return;
    }
    setState(() => _panel = name);
    if (name == 'searchInChat') _inputFocus.unfocus();
    if (name == 'history' && _isDesktopLayout()) _reloadSidebarSessions();
  }

  void _closePanel() {
    if (_panel == null) return;
    setState(() => _panel = null);
  }

  /// Pastikan prompt studio (Presentasi / UI Replication) masuk ke SESI BARU:
  /// kalau masih ada sesi aktif / entri chat, reset ke sesi baru dulu.
  Future<void> _ensureFreshSession() async {
    if (_sessionId == null && _entries.isEmpty) return;
    _newChat();
    await Future<void>.delayed(Duration.zero);
  }

  /// Menu Presentasi / UI Replication: selalu masuk ke SESI CHAT BARU supaya
  /// hasilnya tersimpan di Riwayat Sesi dan bisa dilanjutkan belakangan.
  void _openStudioInNewChat(String name) {
    // Selalu mulai sesi chat BARU saat masuk Presentasi / UI Replication.
    // (Kembali ke menu yang sama saat panelnya sudah terbuka = tetap di
    // sesi baru itu, tidak memaksa reset.)
    if (_panel == name) return;
    _newChat();
    // Jangan biarkan auto-resume (lastSessionId) menarik sesi lama masuk.
    _settings.lastSessionId = '';
    unawaited(_settings.save());
    setState(() => _panel = name);
  }

  /// Panel inline untuk layout desktop; null = bukan panel (tampilan chat).
  Widget? _buildPanel(ThemeData theme) {
    switch (_panel) {
      case 'plugin':
        return PluginScreen(
          embedded: true,
          onExit: _closePanel,
          onInstall: _installPluginFromCatalog,
          onInstallPreset: _installPreset,
          extensionTab: _ExtensionSheet(
            enabled: _extEnabled,
            onToggle: _toggleExtension,
          ),
        );
      case 'scheduler':
        return SchedulerScreen(
          embedded: true,
          onExit: _closePanel,
          onCommand: _runVmCommand,
          onCommandWithResult: _runVmCommandWithResult,
        );
      case 'settings':
        return SettingsScreen(
          embedded: true,
          onExit: () {
            _closePanel();
            _reconnect();
          },
          settings: _settings,
          discoverModels: _discoverModels,
          onApplyModel: _applyModel,
        );
      case 'ppt':
        return PptStudioPage(
          embedded: true,
          onExit: _closePanel,
          onResult: _handlePresentationResult,
        );
      case 'uirepl':
        return UiReplStudioPage(
          embedded: true,
          onExit: _closePanel,
          onResult: _handleUiReplResult,
        );
      case 'terminal':
        return TerminalPage(
          embedded: true,
          onExit: _closePanel,
          config: const TermBridgeConfig(
            baseUrl: DefaultConfig.termBridgeUrl,
            token: DefaultConfig.termBridgeToken,
          ),
        );
      case 'history':
        return _buildHistoryPanel(theme);
      case 'searchInChat':
        return _buildChatSearchPanel(theme);
      default:
        return null;
    }
  }

  /// Panel Cari di chat ini (inline di area konten chat).
  Widget _buildChatSearchPanel(ThemeData theme) {
    final q = _panelSearch.trim().toLowerCase();
    final hits = <int>[];
    if (q.isNotEmpty) {
      for (var i = 0; i < _entries.length; i++) {
        if (_entryText(_entries[i]).toLowerCase().contains(q)) {
          hits.add(i);
        }
      }
    }
    return Material(
      color: theme.colorScheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Cari di chat ini',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Tutup panel',
                  onPressed: _closePanel,
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            color: theme.colorScheme.outlineVariant.withOpacity(0.35),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: TextField(
              controller: _panelSearchCtrl,
              autofocus: true,
              decoration: InputDecoration(
                hintText: 'Cari di chat ini...',
                prefixIcon: const Icon(Icons.search, size: 20),
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onChanged: (v) => setState(() => _panelSearch = v),
            ),
          ),
          if (q.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Ketik kata kunci untuk mencari di '
                  '${_entries.length} pesan yang dimuat.',
                  style: theme.textTheme.bodySmall,
                ),
              ),
            )
          else if (hits.isEmpty)
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Tidak ada hasil di chat ini.'),
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${hits.length} hasil:',
                  style: theme.textTheme.labelSmall,
                ),
              ),
            ),
            Expanded(
              child: ListView(
                children: [
                  for (final i in hits)
                    ListTile(
                      dense: true,
                      leading: Icon(Icons.info_outline, size: 18),
                      title: Text(
                        _entryText(_entries[i]),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                      onTap: () {
                        _closePanel();
                        _jumpToIndexApprox(i);
                      },
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  /// Panel Riwayat Sesi (inline di area konten chat).
  Widget _buildHistoryPanel(ThemeData theme) {
    final q = _panelHistoryQuery.trim().toLowerCase();
    final sessions = _sidebarSessions
        .where(
          (s) =>
              q.isEmpty ||
              s.title.toLowerCase().contains(q) ||
              s.id.toLowerCase().contains(q),
        )
        .toList();
    return Material(
      color: theme.colorScheme.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 8, 4),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Riwayat Sesi',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _reloadSidebarSessions,
                  child: const Text('Muat ulang'),
                ),
                IconButton(
                  tooltip: 'Tutup panel',
                  onPressed: _closePanel,
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
          Divider(
            height: 1,
            color: theme.colorScheme.outlineVariant.withOpacity(0.35),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: TextField(
              controller: _panelHistoryCtrl,
              decoration: InputDecoration(
                hintText: 'Cari chat...',
                prefixIcon: const Icon(Icons.search, size: 20),
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              onChanged: (v) => setState(() => _panelHistoryQuery = v),
            ),
          ),
          Expanded(
            child: sessions.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(16),
                    child: Text(
                      q.isEmpty
                          ? 'Belum ada sesi. Mulai chat baru dari menu.'
                          : 'Sesi tidak ditemukan.',
                      style: theme.textTheme.bodySmall,
                    ),
                  )
                : ListView(
                    padding: const EdgeInsets.fromLTRB(8, 0, 8, 16),
                    children: [
                      for (final s in sessions)
                        ListTile(
                          dense: true,
                          leading: Icon(
                            Icons.chat_bubble_outline_rounded,
                            size: 18,
                            color: _sessionId == s.id
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurfaceVariant,
                          ),
                          title: Text(
                            s.title.isEmpty ? s.id : s.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 13.5,
                              fontWeight: _sessionId == s.id
                                  ? FontWeight.w600
                                  : FontWeight.w400,
                              color: _sessionId == s.id
                                  ? theme.colorScheme.primary
                                  : theme.colorScheme.onSurface,
                            ),
                          ),
                          subtitle: Text(
                            s.id,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 11,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                          onTap: () {
                            _closePanel();
                            _openSidebarSession(s);
                          },
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  @override
  void didChangeMetrics() {
    super.didChangeMetrics();
    // Keyboard buka/tutup: jaga card terakhir tetap terlihat tepat di atas
    // kolom prompt, jadi info terbaru tidak tertutup keyboard saat mengetik.
    if (_inputFocus.hasFocus) {
      void pin() {
        if (!mounted || !_scroll.hasClients) return;
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }

      Future.delayed(const Duration(milliseconds: 300), pin);
      Future.delayed(const Duration(milliseconds: 650), pin);
    }
  }

  void _onInputFocus() {
    if (!_inputFocus.hasFocus) return;
    // Fokus ke kolom prompt: geser card terakhir ke atas prompt (halus).
    Future.delayed(const Duration(milliseconds: 380), () {
      if (!mounted || !_scroll.hasClients) return;
      _scroll.animateTo(
        _scroll.position.maxScrollExtent,
        duration: const Duration(milliseconds: 260),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _inputFocus.addListener(_onInputFocus);
    _settings = widget.settings;
    _scroll.addListener(_onScroll);
    FileViewerPage.agentFetch = _fetchFileSilent;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) UpdateChecker.maybeCheck(context);
    });
    _client.onAgentText = _onAgentText;
    _client.onAgentThought = _onAgentThought;
    _client.onUserMessageChunk = _onUserMessageChunk;
    _client.onToolCall = _onToolCall;
    _client.onPermissionRequest = _onPermissionRequest;
    _client.onLog = (msg, {isError = false}) =>
        _setStatus(msg, isError: isError);
    _client.onDisconnected = () {
      if (mounted) {
        setState(() {
          _status =
              'Terputus â€” tarik ke bawah / tekan ikon untuk sambung ulang';
        });
      }
    };
    // PENTING: initState berjalan di tengah build pertama. Memanggil
    // Navigator.push / setState langsung dari sini (mis. buka layar settings
    // saat server kosong) merusak pipeline frame pertama di release mode
    // -> layar hitam tanpa crash. Selalu tunda sampai frame pertama selesai.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _connectAndResume();
      _reloadSidebarSessions();
    });
  }

  @override
  void dispose() {
    _statusTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    _inputFocus.removeListener(_onInputFocus);
    _inputFocus.dispose();
    _input.dispose();
    _scroll.removeListener(_onScroll);
    _scroll.dispose();
    _sidebarSearchCtrl.dispose();
    _panelSearchCtrl.dispose();
    _panelHistoryCtrl.dispose();
    _client.disconnect();
    super.dispose();
  }

  void _setStatus(String s, {bool isError = false}) {
    if (!mounted) return;
    _statusTimer?.cancel();
    _statusIsError = isError;
    _statusVisible = true;
    setState(() => _status = s);
    // Info sementara (mis. "Terhubung - sesi terakhir dimuat") hilang
    // sendiri dalam 5 detik; error & status terputus tetap tampil.
    final persist =
        isError ||
        s.startsWith('Terputus') ||
        s.startsWith('Menyambung') ||
        s.startsWith('Belum terhubung');
    if (!persist) {
      _statusTimer = Timer(const Duration(seconds: 5), () {
        if (mounted) setState(() => _statusVisible = false);
      });
    }
    if (isError) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(s),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
    }
  }

  bool _showJumpToBottom = false;
  bool _autoFollow = true; // false saat user sengaja scroll naik utk membaca
  _UserMsg? _navTarget;

  /// Auto-follow hanya jalan kalau _autoFollow aktif. Begitu user scroll
  /// naik saat AI menjawab, posisi baca TIDAK diganggu sama sekali.
  /// Follow hidup lagi lewat tombol panah bawah atau scroll ke dasar.
  // --- Penyimpanan riwayat lokal (SQLite) -------------------------------

  // Pagination riwayat: muat bertahap, hemat memori & kuota.
  int? _oldestLoadedId;
  bool _hasMoreHistory = false;
  bool _loadingOlder = false;
  int _dbTotalMessages = 0;

  /// Simpan semua entri yang belum tersimpan ke DB lokal.
  Future<void> _persistEntries() async {
    final sid = _sessionId;
    if (sid == null || sid.isEmpty) return;
    for (final e in _entries) {
      if (e.saved) continue;
      e.saved = true;
      try {
        if (e is _UserMsg) {
          await ChatStore.saveMessage(sid, 'user', e.text);
        } else if (e is _AssistantMsg) {
          await ChatStore.saveMessage(sid, 'assistant', e.text);
        } else if (e is _ThoughtMsg) {
          await ChatStore.saveMessage(sid, 'thought', e.text);
        } else if (e is _ToolEntry) {
          await ChatStore.saveMessage(
            sid,
            'tool',
            e.call.title ?? e.call.name ?? 'tool',
            extra: e.call.toolCallId,
          );
        } else if (e is _InfoMsg) {
          await ChatStore.saveMessage(sid, 'info', e.text);
        }
      } catch (_) {
        e.saved = false; // gagal -> coba lagi turn berikutnya
      }
    }
    // Judul sesi = prompt user pertama.
    try {
      final users = _entries.whereType<_UserMsg>().toList();
      if (users.isNotEmpty) {
        await ChatStore.upsertSession(sid, users.first.text);
      }
    } catch (_) {}
  }

  /// Muat riwayat sesi dari DB lokal (hanya 50 pesan terakhir; sisanya
  /// dimuat bertahap saat scroll ke atas). true kalau ada isinya.
  Future<bool> _loadEntriesFromLocal(String sid) async {
    try {
      final rows = await ChatStore.loadMessagesPage(sid, limit: 50);
      if (rows.isEmpty) return false;
      final loaded = _entriesFromRows(rows);
      _dbTotalMessages = await ChatStore.countMessages(sid);
      _oldestLoadedId = loaded.first.dbId;
      _hasMoreHistory = _dbTotalMessages > loaded.length;
      if (!mounted) return true;
      setState(() {
        _entries
          ..clear()
          ..addAll(loaded);
        for (final e in _entries) {
          if (e is _AssistantMsg) e.expanded = true;
        }
      });
      return true;
    } catch (_) {
      return false;
    }
  }

  /// Ubah baris DB jadi entri chat (dipakai load awal & pagination).
  List<_Entry> _entriesFromRows(List<Map<String, Object?>> rows) {
    final loaded = <_Entry>[];
    for (final r in rows) {
      final kind = (r['kind'] ?? '').toString();
      final content = (r['content'] ?? '').toString();
      final extra = (r['extra'] ?? '').toString();
      switch (kind) {
        case 'user':
          loaded.add(_UserMsg(content)..saved = true);
          break;
        case 'assistant':
          loaded.add(_AssistantMsg(content)..saved = true);
          break;
        case 'thought':
          loaded.add(_ThoughtMsg(content)..saved = true);
          break;
        case 'tool':
          loaded.add(
            _ToolEntry(
              AcpToolCall(
                toolCallId: extra,
                title: content,
                status: 'completed',
              ),
            )..saved = true,
          );
          break;
        default:
          loaded.add(_InfoMsg(content)..saved = true);
      }
      loaded.last.dbId = (r['id'] as int?);
    }
    return loaded;
  }

  /// Muat halaman lebih lama saat user scroll ke atas.
  Future<void> _loadOlderMessages() async {
    if (_loadingOlder || !_hasMoreHistory) return;
    final sid = _sessionId;
    final oldest = _oldestLoadedId;
    if (sid == null || oldest == null) return;
    _loadingOlder = true;
    if (mounted) setState(() {});
    final oldMax = _scroll.hasClients ? _scroll.position.maxScrollExtent : 0.0;
    final prevOffset = _scroll.hasClients ? _scroll.position.pixels : 0.0;
    try {
      final rows = await ChatStore.loadMessagesPage(
        sid,
        limit: 50,
        beforeId: oldest,
      );
      if (rows.isEmpty) {
        _hasMoreHistory = false;
        return;
      }
      final loaded = _entriesFromRows(rows);
      if (!mounted) return;
      setState(() => _entries.insertAll(0, loaded));
      _oldestLoadedId = loaded.first.dbId;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          final added = _scroll.position.maxScrollExtent - oldMax;
          _scroll.jumpTo(
            (prevOffset + added)
                .clamp(0.0, _scroll.position.maxScrollExtent)
                .toDouble(),
          );
        }
      });
    } catch (_) {
    } finally {
      _loadingOlder = false;
      if (mounted) setState(() {});
    }
  }

  Widget _buildOlderIndicator() {
    if (_loadingOlder) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 14),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox(
              width: 14,
              height: 14,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            SizedBox(width: 10),
            Text('Memuat pesan lama...', style: TextStyle(fontSize: 12.5)),
          ],
        ),
      );
    }
    if (!_hasMoreHistory) return const SizedBox.shrink();
    final remaining = (_dbTotalMessages - _entries.length).clamp(0, 999999);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Center(
        child: TextButton.icon(
          onPressed: _loadOlderMessages,
          icon: const Icon(Icons.expand_less, size: 18),
          label: Text(
            remaining > 0
                ? 'Muat $remaining pesan lebih lama'
                : 'Muat pesan lebih lama',
            style: const TextStyle(fontSize: 12.5),
          ),
        ),
      ),
    );
  }

  /// Langsung lompat ke pesan terbaru tanpa animasi (riwayat lokal).
  void _jumpToLatestInstant() {
    _autoFollow = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scroll.hasClients) {
        _scroll.jumpTo(_scroll.position.maxScrollExtent);
      }
    });
  }

  bool _isSessionGone(String m) {
    final s = m.toLowerCase();
    return s.contains('not found') ||
        s.contains('unknown session') ||
        s.contains('invalid session') ||
        s.contains('no such session') ||
        s.contains('tidak ditemukan');
  }

  void _scrollToBottom({bool force = false}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final pos = _scroll.position;
      if (force) {
        _autoFollow = true;
        pos.animateTo(
          pos.maxScrollExtent,
          duration: const Duration(milliseconds: 320),
          curve: Curves.easeOutCubic,
        );
      } else if (_autoFollow && pos.maxScrollExtent - pos.pixels < 60) {
        pos.jumpTo(pos.maxScrollExtent);
      }
    });
  }

  void _jumpToBottom() {
    if (!_scroll.hasClients) return;
    setState(() => _autoFollow = true);
    _scroll.animateTo(
      _scroll.position.maxScrollExtent,
      duration: const Duration(milliseconds: 350),
      curve: Curves.easeOutCubic,
    );
  }

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    // Sampai paling atas -> muat halaman riwayat lebih lama (pagination).
    if (_hasMoreHistory && !_loadingOlder && pos.pixels < 80) {
      _loadOlderMessages();
    }
    final dist = pos.maxScrollExtent - pos.pixels;
    // User scroll naik saat AI menjawab -> matikan auto-follow (bebas baca).
    if (dist > 80 && _autoFollow && _busy) _autoFollow = false;
    // Kembali ke dasar -> hidupkan lagi otomatis.
    if (dist < 40 && !_autoFollow) _autoFollow = true;
    final showJump = dist > 240;
    _UserMsg? target;
    if (pos.pixels > 140) {
      for (final e in _entries) {
        if (e is! _UserMsg) continue;
        final ctx = GlobalObjectKey(e).currentContext;
        if (ctx == null) continue;
        final box = ctx.findRenderObject();
        if (box is! RenderBox || !box.attached) continue;
        if (box.localToGlobal(Offset.zero).dy < 150) target = e;
      }
    }
    if (showJump == _showJumpToBottom && identical(target, _navTarget)) return;
    setState(() {
      _showJumpToBottom = showJump;
      _navTarget = target;
    });
  }

  String _questionTitle(_UserMsg e) {
    final t = e.text.trim().replaceAll('\n', ' ');
    if (t.isEmpty) return '(lampiran)';
    return t.length > 44 ? t.substring(0, 44) + '...' : t;
  }

  Future<void> _connectAndResume() async {
    if (_settings.serverUrl.trim().isEmpty) {
      _setStatus('Server belum diatur â€” buka âš™ untuk mengisi host/token');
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
      _setStatus(
        'Terhubung âœ“  ${caps.isNotEmpty ? "[${caps.join(", ")}]" : ""}',
      );

      final last = _settings.lastSessionId;
      if (last.isNotEmpty) {
        if (await _loadEntriesFromLocal(last)) {
          // Riwayat dari DB lokal: instan, tanpa replay server.
          _sessionId = last;
          _jumpToLatestInstant();
        } else if (_client.supportsLoadSession) {
          try {
            await _client.loadSession(last, _settings.cwd);
            // Riwayat bukan streaming: buka semua lipatan jawaban.
            for (final e in _entries) {
              if (e is _AssistantMsg) e.expanded = true;
            }
            setState(() => _sessionId = last);
            _jumpToLatestInstant();
            _setStatus('Terhubung âœ“ â€” sesi terakhir dimuat');
          } catch (_) {
            // session may no longer exist; start fresh
          }
        }
      }
      if (_sessionId != null && _chosenModel != null) {
        try {
          await _client.setModel(_sessionId!, _chosenModel!);
        } catch (_) {}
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
      // Arsipkan sesi lama agar update telat dari dia tidak bocor ke sini.
      final old = _sessionId;
      if (old != null && old.isNotEmpty) _archivedSessions.add(old);
      // Sesi lama CLAIM: update telat (teks/tool) dari sesi ini diabaikan
      // walau _sessionId masih null sesaat setelah reset.
      _staleSessionId = old;
      _sessionId = null;
      _entries.clear();
      _navTarget = null;
      _showJumpToBottom = false;
      // Panel inline (studio/riwayat/dll) ditutup saat memulai sesi baru.
      _panel = null;
      _status = 'Sesi baru â€” tulis prompt pertama';
    });
    // Jangan biarkan reconnect/auto-resume menarik sesi lama ke sesi baru.
    _settings.lastSessionId = '';
    unawaited(_settings.save());
    _reloadSidebarSessions();
  }

  // --- Throttle streaming: delta token dibuffer, UI refresh maksimal ~16x/dtk.
  // Tanpa ini, setState per token bikin seluruh ListView rebuild (markdown
  // semua pesan di-parse ulang) -> jank saat jawaban streaming.
  Timer? _streamFlush;
  bool _streamDirty = false;

  void _scheduleStreamFlush() {
    if (_streamFlush != null) return;
    _streamFlush = Timer(const Duration(milliseconds: 60), () {
      _streamFlush = null;
      if (!mounted || !_streamDirty) return;
      _streamDirty = false;
      setState(() {});
      _scrollToBottom();
    });
  }

  void _flushStreamNow() {
    _streamFlush?.cancel();
    _streamFlush = null;
    if (!mounted || !_streamDirty) return;
    _streamDirty = false;
    setState(() {});
    _scrollToBottom();
  }

  bool _isStaleSession(String sessionId) =>
      _archivedSessions.contains(sessionId) || sessionId == _staleSessionId;

  void _onAgentText(String sessionId, String delta) {
    if (_sessionId == null) {
      // Jangan mengadopsi sesi lama yang sudah ditinggalkan (Sesi baru).
      if (_isStaleSession(sessionId)) return;
      _sessionId = sessionId;
    }
    if (sessionId != _sessionId) return; // update dari sesi lain, abaikan dulu
    if (_entries.isNotEmpty && _entries.last is _AssistantMsg) {
      (_entries.last as _AssistantMsg).text += delta;
    } else {
      _entries.add(_AssistantMsg(delta));
    }
    _streamDirty = true;
    _scheduleStreamFlush();
  }

  void _onAgentThought(String sessionId, String delta) {
    if (_sessionId == null) {
      if (_isStaleSession(sessionId)) return;
      _sessionId = sessionId;
    }
    if (sessionId != _sessionId) return;
    if (_entries.isNotEmpty && _entries.last is _ThoughtMsg) {
      (_entries.last as _ThoughtMsg).text += delta;
    } else {
      _entries.add(_ThoughtMsg(delta));
    }
    _streamDirty = true;
    _scheduleStreamFlush();
  }

  void _onUserMessageChunk(String sessionId, String delta) {
    // Dipakai saat replay history (session/load).
    if (_sessionId != null && sessionId != _sessionId) return;
    if (_entries.isNotEmpty && _entries.last is _UserMsg) {
      final last = _entries.last as _UserMsg;
      _entries[_entries.length - 1] = _UserMsg(last.text + delta);
    } else {
      _entries.add(_UserMsg(delta));
    }
    _streamDirty = true;
    _scheduleStreamFlush();
  }

  void _onToolCall(String sessionId, AcpToolCall call) {
    if (_sessionId == null) {
      if (_isStaleSession(sessionId)) return;
      _sessionId = sessionId;
    }
    if (sessionId != _sessionId) return;
    final idx = _entries.indexWhere(
      (e) => e is _ToolEntry && e.call.toolCallId == call.toolCallId,
    );
    if (idx >= 0) {
      (_entries[idx] as _ToolEntry).call = call;
    } else {
      _entries.add(_ToolEntry(call));
    }
    _streamDirty = true;
    _scheduleStreamFlush();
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
          req.toolTitle ??
              (req.toolKind != null
                  ? 'Operasi: ${req.toolKind}'
                  : 'Operasi tool'),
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
    if ((text.isEmpty && _attachments.isEmpty) || _connecting) return;
    _input.clear();
    // Keyboard otomatis disembunyikan setelah prompt dikirim.
    FocusManager.instance.primaryFocus?.unfocus();

    final pending = List<_Attachment>.from(_attachments);
    if (_busy) {
      // Turn sedang berjalan -> masuk antrian (ala goose CLI); dikirim
      // otomatis begitu turn ini selesai.
      setState(() {
        _promptQueue.add(_QueuedPrompt(text, pending));
        _attachments.clear();
      });
      return;
    }
    setState(() => _attachments.clear());
    await _sendPrompt(text, pending);
  }

  /// Inti pengiriman satu prompt (dipakai _send dan antrian otomatis).
  Future<void> _sendPrompt(
    String text,
    List<_Attachment> pending, {
    bool fromQueue = false,
  }) async {
    setState(() {
      _entries.add(_UserMsg(text, attachments: pending));
      _busy = true;
    });
    _scrollToBottom(force: true);

    final blocks = <Map<String, dynamic>>[];
    final textParts = <String>[];

    for (final a in pending) {
      if (a.isImage && a.bytes != null) {
        blocks.add({
          'type': 'image',
          'data': base64Encode(a.bytes!),
          'mimeType': a.mime,
        });
      } else if (a.bytes != null && _isTextFile(a)) {
        final content = utf8.decode(a.bytes!, allowMalformed: true);
        final clipped = content.length > 12000
            ? content.substring(0, 12000) + '\n...[dipotong]'
            : content;
        textParts.add('Lampiran file: ${a.name}\n```\n$clipped\n```');
      } else {
        textParts.add(
          'Lampiran file: ${a.name} (${a.mime}) - isi tidak terkirim dari HP',
        );
      }
    }

    final combinedText = [
      if (text.isNotEmpty) text,
      if (textParts.isNotEmpty) textParts.join('\\n\\n'),
    ].join('\\n\\n');

    if (combinedText.isNotEmpty) {
      blocks.add({'type': 'text', 'text': combinedText});
    }
    if (blocks.isEmpty) {
      blocks.add({'type': 'text', 'text': '(lampiran)'});
    }

    String? error;
    for (var attempt = 0; attempt < 2; attempt++) {
      try {
        if (!_client.isConnected) {
          _setStatus(
            attempt == 0
                ? 'Menyambung...'
                : 'Koneksi putus - sambung ulang otomatis...',
          );
          await _reconnect();
        }
        if (!_client.isConnected) {
          throw AcpException('Tidak bisa tersambung ke server');
        }
        _sessionId ??= await _client.newSession(
          _settings.cwd,
          model: _settings.selectedModel,
        );
        _settings.lastSessionId = _sessionId!;
        await _settings.save();
        await _persistEntries(); // simpan prompt user ke DB lokal

        String? stop;
        try {
          stop = await _client.prompt(_sessionId!, blocks);
        } on AcpException catch (e) {
          if (_isSessionGone(e.message)) {
            // Sesi lama hilang dari server (mis. server restart):
            // buat sesi BARU, jangan biarkan prompt nyasar ke sesi lain.
            _setStatus('Sesi lama tidak ada - membuat sesi baru...');
            _sessionId = await _client.newSession(
              _settings.cwd,
              model: _settings.selectedModel,
            );
            _settings.lastSessionId = _sessionId!;
            await _settings.save();
            await _persistEntries();
            stop = await _client.prompt(_sessionId!, blocks);
          } else {
            rethrow;
          }
        }
        // Stream selesai: buka lipatan jawaban terakhir (kalau user tidak
        // mengaturnya sendiri) - AnimatedSize bikin transisinya halus.
        final ai = _entries.lastIndexWhere((e) => e is _AssistantMsg);
        if (ai >= 0) {
          final m = _entries[ai] as _AssistantMsg;
          if (!m.userToggled && !m.expanded) {
            setState(() => m.expanded = true);
          }
        }
        await _persistEntries(); // simpan hasil turn ke DB lokal
        _reloadSidebarSessions();
        _setStatus('Turn selesai ($stop)');
        // Simpan hasil UI Replication (blok html non-deck) ke riwayat studio.
        await _saveUiReplIfAny();
        error = null;
        break;
      } on AcpException catch (e) {
        error = e.message;
        if (attempt == 1 || !_isConnectionError(error)) break;
      } catch (e) {
        error = '$e';
        break;
      }
    }

    if (error != null) {
      _setStatus(error, isError: true);
      _entries.add(_InfoMsg('âš  $error', isError: true));
      if (mounted && !fromQueue) {
        setState(() {
          _attachments.insertAll(0, pending);
        });
      }
    }
    if (mounted) setState(() => _busy = false);
    _flushStreamNow();
    _scrollToBottom(force: true);
    // Ada antrian? Kirim yang paling depan otomatis (antrian habis sendiri).
    if (error == null && _promptQueue.isNotEmpty && mounted) {
      final next = _promptQueue.removeAt(0);
      _setStatus('Antrian: kirim berikutnya...');
      await _sendPrompt(next.text, next.attachments, fromQueue: true);
    }
  }

  void _removeQueued(int index) {
    if (index < 0 || index >= _promptQueue.length) return;
    setState(() => _promptQueue.removeAt(index));
  }

  Future<void> _addDroppedFiles(List<XFile> files) async {
    var added = 0;
    for (final f in files) {
      try {
        final name = f.name;
        final ext = (name.contains('.') ? name.split('.').last : '')
            .toLowerCase();
        final isImage = ['png', 'jpg', 'jpeg', 'webp', 'gif'].contains(ext);
        final bytes = await f.readAsBytes();
        if (!mounted) return;
        setState(() {
          _attachments.add(
            _Attachment(
              name: name,
              path: f.path,
              mime: _mimeFromName(name, isImage ? 'image/$ext' : null),
              bytes: bytes,
              isImage: isImage,
            ),
          );
        });
        added++;
      } catch (_) {
        // File tidak bisa dibaca (blob/uri) -> lewati.
      }
    }
    if (added > 0) {
      _setStatus('$added file dari drag & drop ditambahkan');
    }
  }

  /// Deteksi file teks: blocklist biner (apa pun ekstensi dianggap teks -
  /// termasuk ekstensi custom), nama khusus tanpa ekstensi, dan guard
  /// NUL-byte di konten.
  bool _isTextLike(String name, String ext) {
    const binaryExts = {
      'png',
      'jpg',
      'jpeg',
      'webp',
      'gif',
      'bmp',
      'ico',
      'pdf',
      'doc',
      'docx',
      'xls',
      'xlsx',
      'ppt',
      'pptx',
      'zip',
      'rar',
      '7z',
      'tar',
      'gz',
      'bz2',
      'apk',
      'exe',
      'dll',
      'so',
      'dylib',
      'jar',
      'class',
      'pyc',
      'ttf',
      'otf',
      'woff',
      'woff2',
      'eot',
      'mp3',
      'wav',
      'ogg',
      'flac',
      'mp4',
      'mov',
      'avi',
      'mkv',
      'webm',
      'db',
      'sqlite',
      'bin',
      'dat',
      'iso',
      'psd',
      'ai',
    };
    if (binaryExts.contains(ext)) return false;
    const specialNames = {
      'dockerfile',
      'makefile',
      'license',
      'readme',
      'jenkinsfile',
      'vagrantfile',
      'rakefile',
      'gemfile',
      'procfile',
      'cmakelists',
      '.gitignore',
      '.gitattributes',
      '.env',
      '.env.local',
    };
    if (specialNames.contains(name.toLowerCase())) return true;
    // Ekstensi tidak dikenal / tanpa ekstensi -> anggap teks.
    return true;
  }

  /// Guard konten: ada NUL byte di awal file = hampir pasti biner,
  /// jangan dikirim sebagai teks.
  bool _isTextFile(_Attachment a) {
    if (!_isTextLike(a.name, a.ext)) return false;
    final b = a.bytes;
    if (b == null) return false;
    final limit = b.length < 8192 ? b.length : 8192;
    for (var i = 0; i < limit; i++) {
      if (b[i] == 0) return false;
    }
    return true;
  }

  bool _isConnectionError(String m) {
    final s = m.toLowerCase();
    return s.contains('terputus') ||
        s.contains('terhubung') ||
        s.contains('koneksi') ||
        s.contains('socket') ||
        s.contains('timeout');
  }

  // --- Drag & drop file (desktop) -------------------------------------------

  Future<void> _onDragDone(DropDoneDetails details) async {
    var added = 0;
    for (final f in details.files) {
      try {
        final name = f.name;
        final ext = (name.contains('.') ? name.split('.').last : '')
            .toLowerCase();
        final isImage = ['png', 'jpg', 'jpeg', 'webp', 'gif'].contains(ext);
        final bytes = await File(f.path).readAsBytes();
        if (!mounted) return;
        setState(() {
          _attachments.add(
            _Attachment(
              name: name,
              path: f.path,
              mime: isImage
                  ? _mimeFromName(name, 'image/$ext')
                  : _mimeForExt(ext),
              bytes: bytes,
              isImage: isImage,
            ),
          );
        });
        added++;
      } catch (e) {
        _setStatus('Gagal baca ${f.name}: $e', isError: true);
      }
    }
    if (added > 0) _setStatus('$added file dari drag & drop ditambahkan');
  }

  Future<void> _pickAttachment() async {
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Foto / Screenshot'),
              subtitle: const Text('Pilih gambar dari galeri'),
              onTap: () => Navigator.pop(ctx, 'gallery'),
            ),
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Kamera'),
              subtitle: const Text('Ambil foto baru'),
              onTap: () => Navigator.pop(ctx, 'camera'),
            ),
            ListTile(
              leading: const Icon(Icons.attach_file_rounded),
              title: const Text('File'),
              subtitle: const Text('PDF, MD, TXT, DOC, Excel, dll'),
              onTap: () => Navigator.pop(ctx, 'file'),
            ),
          ],
        ),
      ),
    );
    if (action == null || !mounted) return;
    try {
      if (action == 'gallery' || action == 'camera') {
        final x = await _picker.pickImage(
          source: action == 'camera' ? ImageSource.camera : ImageSource.gallery,
          maxWidth: 1600,
          maxHeight: 1600,
          imageQuality: 82,
        );
        if (x == null) return;
        final bytes = await x.readAsBytes();
        if (!mounted) return;
        setState(() {
          _attachments.add(
            _Attachment(
              name: x.name,
              path: x.path,
              mime: _mimeFromName(x.name, x.mimeType),
              bytes: bytes,
              isImage: true,
            ),
          );
        });
        _setStatus('Gambar ditambahkan (${(bytes.length / 1024).round()} KB)');
        return;
      }

      final files = await FilePicker.pickFiles(type: FileType.any);
      if (files.isEmpty || !mounted) return;
      for (final f in files) {
        final name = f.name;
        final path = f.path ?? name;
        final ext = (name.contains('.') ? name.split('.').last : '')
            .toLowerCase();
        final isImage = ['png', 'jpg', 'jpeg', 'webp', 'gif'].contains(ext);
        Uint8List? bytes;
        if (f.path != null) {
          bytes = await File(f.path!).readAsBytes();
        }
        final mime = _mimeFromName(name, isImage ? 'image/$ext' : null);
        if (!mounted) return;
        setState(() {
          _attachments.add(
            _Attachment(
              name: name,
              path: path,
              mime: isImage ? mime : _mimeForExt(ext),
              bytes: bytes,
              isImage: isImage,
            ),
          );
        });
      }
      _setStatus('${files.length} file ditambahkan');
    } catch (e) {
      _setStatus('Gagal memilih file: $e', isError: true);
    }
  }

  String _mimeFromName(String name, String? reported) {
    if (reported != null && reported.startsWith('image/')) return reported;
    final lower = name.toLowerCase();
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.gif')) return 'image/gif';
    if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
    return 'application/octet-stream';
  }

  String _mimeForExt(String ext) {
    switch (ext) {
      case 'pdf':
        return 'application/pdf';
      case 'md':
      case 'txt':
      case 'log':
        return 'text/plain';
      case 'json':
        return 'application/json';
      case 'csv':
        return 'text/csv';
      case 'html':
        return 'text/html';
      case 'xml':
        return 'application/xml';
      case 'doc':
        return 'application/msword';
      case 'docx':
        return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
      case 'xls':
        return 'application/vnd.ms-excel';
      case 'xlsx':
        return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
      case 'ppt':
        return 'application/vnd.ms-powerpoint';
      case 'pptx':
        return 'application/vnd.openxmlformats-officedocument.presentationml.presentation';
      default:
        return 'application/octet-stream';
    }
  }

  void _stop() {
    if (_sessionId != null) {
      _client.cancel(_sessionId!);
      _setStatus('Meminta stop...');
    }
  }

  // --- Extension picker (top-bar) -------------------------------------------

  /// Toggle dikirim sebagai prompt ke agent â€” eksekusinya lewat extension
  /// bawaan "Extension Manager" (default aktif), sehingga berlaku untuk
  /// sesi berjalan tanpa restart. Jejaknya transparan di chat.
  Future<void> _toggleExtension(_ExtInfo ext, bool on) async {
    setState(() => _extEnabled[ext.id] = on);
    final aksi = on ? 'AKTIFKAN' : 'MATIKAN';
    await _sendAgentCommand(
      'Manajemen extension: $aksi extension "${ext.name}" untuk session ini. '
      'Gunakan tool extension manager (action enable/disable). '
      'Balas sesingkat mungkin.',
    );
  }

  /// Kirim prompt tanpa lewat composer (dipakai fitur manajemen).
  // --- Model switching (Settings > MODEL) -------------------------------

  /// Model terpilih di settings (null kalau belum memilih).
  String? get _chosenModel =>
      _settings.selectedModel.isEmpty ? null : _settings.selectedModel;

  /// Ambil daftar model dari server (session configOptions - inventory
  /// provider). Fallback: buat sesi sementara kalau sesi aktif belum
  /// memberi daftar.
  Future<List<ModelConfig>> _discoverModels() async {
    if (!_client.isConnected) {
      _setStatus('Menyambung...');
      await _reconnect();
    }
    if (!_client.isConnected) {
      throw Exception('Tidak terhubung ke server goose');
    }
    var ctx = _client.activeContext;
    if (ctx == null || ctx.models.isEmpty) {
      try {
        // Sesi sementara hanya untuk minta daftar model; id tidak dipakai.
        await _client.newSession(_settings.cwd, model: _chosenModel);
        ctx = _client.activeContext;
      } catch (_) {}
    }
    if (ctx == null || ctx.models.isEmpty) {
      throw Exception(
        'Server tidak memberi daftar model (configOptions kosong) - '
        'cek provider di VM (goose configure).',
      );
    }
    final found = ctx.models
        .map((m) => ModelConfig.fromBridge(m.value, name: m.name))
        .toList();
    try {
      await _settings.mergeBridgeModels(found);
    } catch (_) {}
    return found;
  }

  /// Terapkan model ke sesi berjalan via ACP session/set_config_option
  /// (tanpa restart aplikasi/sesi).
  Future<bool> _applyModel(String modelId) async {
    final sid = _sessionId;
    if (sid == null || sid.isEmpty) {
      _setStatus('Belum ada sesi aktif - model dipakai saat sesi dibuat');
      return false;
    }
    try {
      final used = await _client.setModel(sid, modelId);
      if (used != null && used.isNotEmpty) {
        _setStatus('Model aktif: $used');
        return true;
      }
      return false;
    } catch (e) {
      _setStatus('Gagal ganti model: $e', isError: true);
      return false;
    }
  }

  // --- File viewer: baca isi file via agent TANPA menyentuh chat ----------
  // Dipakai FileViewerPage.agentFetch di mobile: bikin sesi ACP karantina,
  // jadi prompt "Baca file ini..." tidak pernah muncul di chat dan AI tidak
  // malah menanggapinya sebagai perintah user.
  Future<String?> _fetchFileSilent(String path) async {
    try {
      if (!_client.isConnected) {
        await _reconnect();
      }
      if (!_client.isConnected) return null;
      return await _client.readFileSilent(
        path: path,
        cwd: _settings.cwd,
        model: _chosenModel,
      );
    } catch (_) {
      return null;
    }
  }

  // --- Scheduler: jalankan perintah VM via chat -------------------------

  Future<void> _runVmCommand(String prompt) async {
    Navigator.of(context).popUntil((r) => r.isFirst);
    if (_busy || _connecting) {
      _setStatus('Tunggu proses berjalan selesai dulu', isError: true);
      return;
    }
    _input.text = prompt;
    await _send();
  }

  /// Kirim prompt via agent TANPA pindah halaman (dipakai Scheduler untuk
  /// memuat daftar job) - hasil: teks assistant terakhir dari turn ini.
  Future<String?> _runVmCommandWithResult(String prompt) async {
    if (_busy || _connecting) return null;
    setState(() {
      _entries.add(_UserMsg(prompt));
      _busy = true;
    });
    _scrollToBottom(force: true);
    String? result;
    try {
      if (!_client.isConnected) {
        _setStatus('Menyambung...');
        await _reconnect();
      }
      if (!_client.isConnected) {
        throw AcpException('Tidak bisa tersambung ke server');
      }
      _sessionId ??= await _client.newSession(
        _settings.cwd,
        model: _chosenModel,
      );
      _settings.lastSessionId = _sessionId!;
      await _settings.save();
      await _persistEntries();
      await _client.prompt(_sessionId!, [
        {'type': 'text', 'text': prompt},
      ]);
      await _persistEntries();
      _setStatus('Turn selesai');
      await _saveUiReplIfAny();
      for (final e in _entries.reversed) {
        if (e is _AssistantMsg && e.text.trim().isNotEmpty) {
          result = e.text;
          break;
        }
      }
    } catch (_) {
      result = null;
    }
    if (mounted) setState(() => _busy = false);
    _scrollToBottom(force: true);
    return result;
  }

  Future<void> _installPluginFromCatalog(
    PluginMeta meta,
    Map<String, String> envValues,
  ) async {
    // Balik ke halaman chat supaya proses instalasi kelihatan langsung.
    Navigator.of(context).popUntil((r) => r.isFirst);
    if (_busy || _connecting) {
      _setStatus('Tunggu proses berjalan selesai dulu', isError: true);
      return;
    }
    _input.text = _pluginInstallPrompt(meta, envValues);
    await _send();
    // Turn selesai: catat plugin terpasang di HP.
    try {
      final inst = await PluginStore.loadInstalled();
      inst.add(meta.id);
      await PluginStore.saveInstalled(inst);
    } catch (_) {}
    if (mounted) setState(() {});
  }

  /// Fase 3: pasang seluruh plugin preset proyek dalam SATU tugas agent.
  Future<void> _installPreset(List<PluginMeta> metas) async {
    if (metas.isEmpty) return;
    Navigator.of(context).popUntil((r) => r.isFirst);
    if (_busy || _connecting) {
      _setStatus('Tunggu proses berjalan selesai dulu', isError: true);
      return;
    }
    _input.text = _presetInstallPrompt(metas);
    await _send();
    try {
      final inst = await PluginStore.loadInstalled();
      for (final m in metas) {
        inst.add(m.id);
      }
      await PluginStore.saveInstalled(inst);
    } catch (_) {}
    if (mounted) setState(() {});
  }

  String _presetInstallPrompt(List<PluginMeta> metas) {
    final buf = StringBuffer()
      ..write(
        'TUGAS: siapkan preset proyek di VM ini. Pasang ${metas.length} '
        'plugin goose berikut SATU PER SATU sesuai urutan, tanpa bertanya '
        'ulang, tanpa mengubah extension lain yang sudah ada.\n',
      );
    for (var i = 0; i < metas.length; i++) {
      final meta = metas[i];
      final safeId = meta.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '-');
      final isSkill = meta.type == PluginType.promptPack;
      final dir = isSkill
          ? r'C:\Users\Admin\goose-plugins\skills'
          : r'C:\Users\Admin\goose-plugins';
      buf.write(
        '\n=== PLUGIN ${i + 1}/${metas.length}: ${meta.name} '
        '(id: ${meta.id}, jenis: ${meta.typeLabel}) ===\n',
      );
      if (isSkill) {
        buf.write(
          '1. git clone ${meta.source} ke $dir\\$safeId\\ '
          '(kalau folder sudah ada: git pull).\n'
          '2. Temukan SKILL.md / README.md di repo itu.\n'
          '3. Buat $dir\\$safeId\\plugin.yaml berisi id, name, source, '
          'jenis: skill, tanggal.\n'
          '4. Buat $dir\\$safeId\\SUMMARY.md: ringkasan ATURAN UTAMA skill '
          '(maks 15 baris, poin-poin, bahasa Indonesia).\n',
        );
      } else {
        buf.write(
          '1. Buat folder $dir\\$safeId\\ kalau belum ada.\n'
          '2. Simpan $dir\\$safeId\\plugin.yaml (id, name, jenis, perintah '
          'jalan: ${meta.runLabel}, source: ${meta.source}).\n'
          '3. Siapkan dependency: npx -> cek "node --version"; uvx -> cek '
          '"uv --version" (belum ada: pip install uv); repo -> git clone.\n'
          '4. Daftarkan: cek dulu "goose mcp add --help" untuk syntax yang '
          'benar, lalu tambahkan plugin ini.\n',
        );
      }
      buf.write(
        '5. Selesaikan plugin ini dulu, baru lanjut plugin berikutnya.\n',
      );
    }
    buf.write(
      '\nTERAKHIR:\n'
      '- Verifikasi semua plugin terdaftar (goose mcp list / cek folder).\n'
      '- Perbarui C:\\Users\\Admin\\goose-plugins\\installed.json: tambah '
      'entry id + timestamp untuk SEMUA plugin di atas (pertahankan entry '
      'lama).\n'
      '- Laporkan ringkas per plugin: BERHASIL/GAGAL + kendala + cara '
      'memakainya di sesi baru.\n',
    );
    return buf.toString();
  }

  String _pluginInstallPrompt(PluginMeta meta, Map<String, String> env) {
    if (meta.type == PluginType.promptPack) return _skillInstallPrompt(meta);
    final safeId = meta.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '-');
    final dir = r'C:\Users\Admin\goose-plugins';
    final cmd = meta.runLabel;
    final envLines = env.isEmpty
        ? '(tidak ada API key)'
        : env.entries.map((e) => '  - ${e.key}=${e.value}').join('\n');
    return 'TUGAS: instal plugin goose "${meta.name}" di VM ini. '
        'Kerjakan langkah berurutan tanpa bertanya ulang.\n\n'
        'INFO PLUGIN:\n'
        '- ID: ${meta.id}\n'
        '- Source: ${meta.source.isNotEmpty ? meta.source : '(tidak ada)'}\n'
        '- Jenis: ${meta.typeLabel}\n'
        '- Perintah jalan: ${cmd.isEmpty ? '(lihat Source)' : cmd}\n'
        '- API key/env:\n$envLines\n\n'
        'LANGKAH:\n'
        '1. Buat folder $dir\\$safeId\\ kalau belum ada.\n'
        '2. Simpan metadata ke file $dir\\$safeId\\plugin.yaml '
        '(id, name, version, author, jenis, perintah jalan, source, tanggal).\n'
        '3. Siapkan dependency: kalau perintah pakai npx cek "node --version"; '
        'kalau pakai uvx cek "uv --version" (kalau belum ada: pip install uv); '
        'kalau Source adalah repo yang perlu di-clone, git clone ke folder tadi.\n'
        '4. Daftarkan sebagai extension goose: cek dulu "goose mcp add --help" '
        'untuk syntax yang benar, lalu tambahkan dengan perintah di atas. '
        'JANGAN mengubah extension lain yang sudah ada.\n'
        '5. Verifikasi plugin terdaftar (goose mcp list atau cara lain).\n'
        '6. Perbarui indeks $dir\\installed.json: tambah entry id + timestamp '
        '(buat file kalau belum ada, pertahankan entry lama).\n'
        '7. Laporkan ringkas: BERHASIL/GAGAL, kendala, dan cara memakai '
        'plugin ini di sesi baru.';
  }

  /// Instal paket skill (ekosistem Claude) - goose clone + buat ringkasan.
  String _skillInstallPrompt(PluginMeta meta) {
    final safeId = meta.id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '-');
    final dir = r'C:\Users\Admin\goose-plugins\skills';
    return 'TUGAS: pasang paket skill/instruksi agar bisa dipakai goose di '
        'VM ini. Kerjakan berurutan tanpa bertanya ulang.\n\n'
        'INFO:\n'
        '- ID: ${meta.id}\n'
        '- Nama: ${meta.name}\n'
        '- Source: ${meta.source}\n'
        '- Deskripsi: ${meta.description}\n\n'
        'LANGKAH:\n'
        '1. git clone ${meta.source} ke folder $dir\\$safeId\\ '
        '(kalau folder sudah ada: git pull).\n'
        '2. Jelajahi repo: temukan SKILL.md / README.md / file instruksi '
        'utamanya.\n'
        '3. Buat file $dir\\$safeId\\plugin.yaml berisi metadata: id, name, '
        'source, jenis: skill, tanggal, ringkasan 1 kalimat.\n'
        '4. Buat file $dir\\$safeId\\SUMMARY.md: ringkasan ATURAN UTAMA '
        'skill itu (maksimal 15 baris, poin-poin, bahasa Indonesia).\n'
        '5. Perbarui indeks C:\Users\Admin\goose-plugins\\installed.json: '
        'tambah entry id + timestamp + jenis: skill (pertahankan entry lama).\n'
        '6. Laporkan ringkas: nama skill, fungsinya, dan KAPAN goose '
        'sebaiknya mengikuti skill ini di sesi berikutnya.';
  }

  Future<void> _sendAgentCommand(String text) async {
    if (_busy || _connecting) {
      _setStatus('Tunggu proses berjalan selesai dulu');
      return;
    }
    setState(() {
      _entries.add(_UserMsg(text));
      _busy = true;
    });
    _scrollToBottom(force: true);
    String? error;
    try {
      if (!_client.isConnected) {
        _setStatus('Menyambung...');
        await _reconnect();
      }
      if (!_client.isConnected) {
        throw AcpException('Tidak bisa tersambung ke server');
      }
      _sessionId ??= await _client.newSession(
        _settings.cwd,
        model: _chosenModel,
      );
      _settings.lastSessionId = _sessionId!;
      await _settings.save();
      await _persistEntries(); // simpan prompt user ke DB lokal
      await _client.prompt(_sessionId!, [
        {'type': 'text', 'text': text},
      ]);
      await _persistEntries(); // simpan hasil turn ke DB lokal
      _setStatus('Turn selesai');
    } on AcpException catch (e) {
      error = e.message;
    } catch (e) {
      error = '$e';
    }
    if (error != null) {
      _setStatus(error, isError: true);
      _entries.add(_InfoMsg('âš  $error', isError: true));
    }
    if (mounted) setState(() => _busy = false);
    _scrollToBottom(force: true);
  }

  Widget _buildSearchResults(BuildContext ctx, String q) {
    final theme = Theme.of(ctx);
    return FutureBuilder<List<Map<String, Object?>>>(
      key: ValueKey('chatsearch-$q'),
      future: ChatStore.searchMessages(q),
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.all(16),
            child: Center(
              child: SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          );
        }
        final rows = snap.data ?? const [];
        if (rows.isEmpty) {
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Text(
              'Tidak ada chat yang cocok dengan "$q".',
              style: theme.textTheme.bodySmall,
            ),
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  '${rows.length} hasil di semua chat (terbaru dulu):',
                  style: theme.textTheme.labelSmall,
                ),
              ),
            ),
            for (final r in rows) _searchResultTile(ctx, r),
          ],
        );
      },
    );
  }

  Widget _searchResultTile(BuildContext ctx, Map<String, Object?> r) {
    final theme = Theme.of(ctx);
    final kind = (r['kind'] ?? '').toString();
    final icon = switch (kind) {
      'user' => Icons.person_outline,
      'assistant' => Icons.smart_toy_outlined,
      'thought' => Icons.psychology_outlined,
      'tool' => Icons.build_outlined,
      '' => Icons.forum_outlined,
      _ => Icons.info_outline,
    };
    final content = (r['content'] ?? '')
        .toString()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    final t = (r['title'] ?? '').toString();
    final ms = int.tryParse('${r['created_at'] ?? ''}');
    final dt = ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
    final when = dt == null
        ? ''
        : '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')} '
              '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}';
    return ListTile(
      dense: true,
      leading: Icon(icon, size: 20),
      title: Text(
        t.isEmpty ? (r['session_id'] ?? '').toString() : t,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
      ),
      subtitle: Text(
        kind.isEmpty
            ? 'Cocok di judul chat - ketuk untuk buka'
            : (content.isEmpty ? '(kosong)' : content),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontSize: 12.5),
      ),
      trailing: when.isEmpty
          ? null
          : Text(
              when,
              style: TextStyle(
                fontSize: 11,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
      onTap: () {
        final sid = (r['session_id'] ?? '').toString();
        if (sid.isEmpty) return;
        Navigator.pop(
          ctx,
          AcpSessionInfo(sessionId: sid, cwd: _settings.cwd, title: t),
        );
      },
    );
  }

  /// Cari pesan di chat aktif (semua entri yang sudah dimuat).
  void _searchInChat() {
    final qC = TextEditingController();
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: StatefulBuilder(
          builder: (ctx, setSt) {
            final q = qC.text.trim().toLowerCase();
            final hits = <int>[];
            if (q.isNotEmpty) {
              for (var i = 0; i < _entries.length; i++) {
                if (_entryText(_entries[i]).toLowerCase().contains(q)) {
                  hits.add(i);
                }
              }
            }
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: qC,
                      autofocus: true,
                      decoration: InputDecoration(
                        hintText: 'Cari di chat ini...',
                        prefixIcon: const Icon(Icons.search, size: 20),
                        isDense: true,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                        ),
                      ),
                      onChanged: (_) => setSt(() {}),
                    ),
                    const SizedBox(height: 8),
                    if (q.isEmpty)
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          'Ketik kata kunci untuk mencari di '
                          '${_entries.length} pesan yang dimuat.',
                          style: Theme.of(ctx).textTheme.bodySmall,
                        ),
                      )
                    else if (hits.isEmpty)
                      const Align(
                        alignment: Alignment.centerLeft,
                        child: Padding(
                          padding: EdgeInsets.symmetric(vertical: 8),
                          child: Text('Tidak ada hasil di chat ini.'),
                        ),
                      )
                    else ...[
                      Align(
                        alignment: Alignment.centerLeft,
                        child: Text(
                          '${hits.length} hasil:',
                          style: Theme.of(ctx).textTheme.labelSmall,
                        ),
                      ),
                      Flexible(
                        child: ListView(
                          shrinkWrap: true,
                          children: [
                            for (final i in hits)
                              ListTile(
                                dense: true,
                                leading: Icon(switch (_entries[i]) {
                                  _UserMsg() => Icons.person_outline,
                                  _AssistantMsg() => Icons.smart_toy_outlined,
                                  _ThoughtMsg() => Icons.psychology_outlined,
                                  _ => Icons.info_outline,
                                }, size: 18),
                                title: Text(
                                  _entryText(_entries[i]),
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 13),
                                ),
                                onTap: () {
                                  Navigator.pop(ctx);
                                  _jumpToIndexApprox(i);
                                },
                              ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  String _entryText(_Entry e) {
    if (e is _UserMsg) return e.text;
    if (e is _AssistantMsg) return e.text;
    if (e is _ThoughtMsg) return e.text;
    if (e is _InfoMsg) return e.text;
    if (e is _ToolEntry) return e.call.title ?? e.call.name ?? '';
    return '';
  }

  /// Lompat perkiraan ke entri ke-[idx] (posisi proporsional).
  void _jumpToIndexApprox(int idx) {
    if (!_scroll.hasClients) return;
    final n = _entries.length;
    if (n <= 1) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final target = _scroll.position.maxScrollExtent * (idx / n);
      _scroll.animateTo(
        target.clamp(0.0, _scroll.position.maxScrollExtent).toDouble(),
        duration: const Duration(milliseconds: 320),
        curve: Curves.easeOutCubic,
      );
    });
  }

  // --- Fase 2: instal plugin dari katalog via agent (di chat) -----------

  Future<void> _newPresentation() async {
    final res = await Navigator.of(context).push<PptStudioResult>(
      MaterialPageRoute(builder: (_) => const PptStudioPage()),
    );
    if (res == null || !mounted) return;
    await _handlePresentationResult(res);
  }

  /// Hasil dari studio Presentasi (panel inline desktop maupun halaman push).
  Future<void> _handlePresentationResult(PptStudioResult res) async {
    if (!mounted) return;
    _closePanel();
    if (_busy || _connecting) {
      _setStatus('Tunggu dulu, masih ada proses berjalan...');
      return;
    }
    // Presentasi = sesi chat BARU: jangan kirim ke sesi yang sedang tampil.
    await _ensureFreshSession();
    // Rakit kerangka deck (tema + variasi layout) untuk konteks prompt.
    final outline = PptOutlineBuilder.fromInput(
      topic: res.topic,
      theme: res.theme,
      notes: res.notes,
    );
    final lines = _presentationPrompt(
      res.topic,
      res.theme,
      res.slideCount,
      res.images,
      outline,
      replicateUi: res.replicateUi,
    );

    // Kirim gambar contoh layout bila ada (terlampir ke prompt).
    setState(() {
      for (final im in res.images) {
        _attachments.add(
          _Attachment(
            name: im.name,
            path: im.name,
            mime: im.mime,
            bytes: im.bytes,
            isImage: true,
          ),
        );
      }
    });
    _input.text = lines;
    await _send();
  }

  /// Simpan hasil UI Replication (blok html non-deck dari jawaban terakhir)
  /// ke riwayat lokal supaya bisa dibuka lagi dari studio.
  Future<void> _saveUiReplIfAny() async {
    try {
      final fence = '```';
      final re = RegExp(
        fence + r'html\s*\n([\s\S]*?)' + fence,
        caseSensitive: false,
      );
      String? html;
      for (final e in _entries.reversed) {
        if (e is _AssistantMsg && e.text.contains(fence + 'html')) {
          final m = re.firstMatch(e.text);
          final code = (m?.group(1) ?? '').trim();
          if (code.isNotEmpty && !PptDeckParser.looksLikeDeck(code)) {
            html = code;
          }
          break;
        }
      }
      if (html == null) return;
      final title = RegExp(
        r'<title[^>]*>([\s\S]*?)</title>',
        caseSensitive: false,
      ).firstMatch(html)?.group(1)?.trim();
      final h1 = RegExp(
        r'<h1[^>]*>([\s\S]*?)</h1>',
        caseSensitive: false,
      ).firstMatch(html)?.group(1)?.trim();
      final name = (title != null && title.isNotEmpty)
          ? title
          : (h1 != null && h1.isNotEmpty ? h1 : 'UI Replication');
      if (name.trim().isEmpty) return;
      await UiReplStore.add(
        UiReplHistoryItem(
          name: name.trim(),
          html: html,
          createdAt: DateTime.now(),
        ),
      );
    } catch (_) {}
  }

  /// Fitur UI Replication: ubah screenshot / deskripsi UI menjadi satu file
  /// HTML mandiri yang bisa langsung dipratinjau di chat (kartu Preview Web).
  Future<void> _newUiReplication() async {
    final res = await Navigator.of(context).push<UiReplResult>(
      MaterialPageRoute(builder: (_) => const UiReplStudioPage()),
    );
    if (res == null || !mounted) return;
    await _handleUiReplResult(res);
  }

  /// Hasil dari studio UI Replication (panel inline desktop / halaman push).
  Future<void> _handleUiReplResult(UiReplResult res) async {
    if (!mounted) return;
    _closePanel();

    // Dari riwayat: tampilkan langsung HTML tersimpan di chat.
    if (res.output.startsWith('history:')) {
      final html = res.output.substring('history:'.length);
      if (html.trim().isEmpty) return;
      const fence = '```';
      setState(() {
        _entries.add(_UserMsg('UI Replication: ${res.name}'));
        _entries.add(
          _AssistantMsg(
            '$fence'
            'html\n$html\n$fence',
          ),
        );
      });
      await _persistEntries();
      _scrollToBottom(force: true);
      return;
    }

    if (_busy || _connecting) {
      _setStatus('Tunggu dulu, masih ada proses berjalan...');
      return;
    }
    // UI Replication = sesi chat BARU: jangan kirim ke sesi yang sedang tampil.
    await _ensureFreshSession();

    final prompt = uiReplicationPrompt(
      name: res.name,
      description: res.description,
      framework: res.framework,
      device: res.device,
      imageCount: res.images.length,
      includeJs: res.includeJs,
    );

    // Lampirkan screenshot referensi ke prompt.
    setState(() {
      for (final im in res.images) {
        _attachments.add(
          _Attachment(
            name: im.name,
            path: im.name,
            mime: im.mime,
            bytes: im.bytes,
            isImage: true,
          ),
        );
      }
    });
    _input.text = prompt;
    await _send();
  }

  /// Prompt presentasi: menyebut tema, jumlah slide, gaya visual, dan
  /// melampirkan contoh layout (gambar) agar Goose meniru nuansanya.
  String _presentationPrompt(
    String topic,
    PptTheme theme,
    int slideCount,
    List<PptStudioImage> images,
    PptOutline outline, {
    bool replicateUi = false,
  }) {
    final b = StringBuffer();
    b.writeln(
      'Buat presentasi "$topic" (sekitar $slideCount slide). '
      'Gaya visual: tema "${theme.name}" (${theme.tagline}); '
      'warna latar #${theme.bg}, aksen #${theme.accent} dan #${theme.accent2}, '
      'teks #${theme.text}. Font judul ${theme.display}, isi ${theme.body}. '
      'Motif latar: ${theme.pattern}.',
    );
    b.writeln(
      'WAJIB pakai fitur slide Goose Aye: balas HANYA satu blok kode ```html '
      'yang diawali komentar '
      '<!-- goose-aye:deck title="Judul" theme="${theme.id}" --> '
      'lalu <section class="slide" data-kind="cover"> ... </section> '
      'berisi <h1> + <ul><li>. Variasikan layout: cover hero di awal, '
      'section di tengah, content 4-5 poin, penutup "Terima Kasih". '
      'Boleh pakai data-bg / data-accent untuk variasi warna tiap slide. '
      'JANGAN jalankan Python/script di VM, JANGAN buat file .pptx, JANGAN '
      'pakai library eksternal - dek dirender langsung oleh aplikasi Goose '
      'Aye dan bisa di-export ke PPT/Google Slides dari aplikasi.',
    );
    if (replicateUi) {
      b.writeln(
        'MODE UI REPLICATION: slide harus mereplikasi tampilan UI dari '
        'gambar/screenshot referensi yang dilampirkan - tiru layout, warna, '
        'komponen (tombol, kartu, navbar), tipografi, dan spacing-nya '
        'sedekat mungkin. Boleh menambahkan blok HTML/CSS kecil (inline '
        'style) di dalam slide untuk meniru elemen UI. '
        'Jika tidak ada screenshot, buat replikasi UI untuk "$topic".',
      );
    }
    if (images.isNotEmpty) {
      b.writeln(
        'Perhatikan ${images.length} foto layout/contoh yang dilampirkan: '
        'tiru nuansa tata letak, hierarki teks, dan warna utamanya.',
      );
    }
    if (outline.slides.length > 2) {
      b.writeln('');
      b.writeln('Kerangka ide (boleh dikembangkan):');
      for (final s in outline.slides) {
        final bl = s.bullets.isEmpty ? '' : ' - ${s.bullets.join('; ')}';
        b.writeln('- ${s.title}$bl');
      }
    }
    return b.toString();
  }

  Future<void> _openSessions() async {
    if (!_client.isConnected) {
      _setStatus('Belum terhubung', isError: true);
      return;
    }
    if (!_client.supportsSessionList) {
      _setStatus(
        'Server tidak mendukung session/list (capability tidak diiklankan)',
        isError: true,
      );
      return;
    }
    List<AcpSessionInfo> sessions = [];
    try {
      sessions = await _client.listSessions(cwd: _settings.cwd);
    } catch (e) {
      // Server gagal: tampilkan riwayat dari DB lokal (SQLite).
      try {
        final rows = await ChatStore.listSessions();
        sessions = rows
            .map(
              (r) => AcpSessionInfo(
                sessionId: (r['session_id'] ?? '').toString(),
                cwd: _settings.cwd,
                title: (r['title'] ?? '').toString(),
              ),
            )
            .where((s) => s.sessionId.isNotEmpty)
            .toList();
      } catch (_) {
        sessions = const [];
      }
      if (sessions.isEmpty) {
        _setStatus('Gagal ambil riwayat: $e', isError: true);
        return;
      }
    }
    if (!mounted) return;
    final selected = await showModalBottomSheet<AcpSessionInfo>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) {
        var local = List<AcpSessionInfo>.from(sessions);
        var q = '';
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            return SafeArea(
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: MediaQuery.of(ctx).size.height * 0.72,
                ),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                      child: Text(
                        'Riwayat sesi (${local.length})',
                        style: Theme.of(ctx).textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text(
                        'Geser ke kanan untuk hapus sesi.',
                        style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: TextField(
                        decoration: InputDecoration(
                          hintText: 'Cari di semua chat...',
                          prefixIcon: const Icon(Icons.search, size: 20),
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(10),
                          ),
                        ),
                        onChanged: (v) => setModalState(() => q = v),
                      ),
                    ),
                    if (q.trim().isNotEmpty)
                      _buildSearchResults(ctx, q.trim())
                    else if (local.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(16),
                        child: Text('Belum ada sesi di server.'),
                      ),
                    if (q.trim().isEmpty)
                      ...local.map(
                        (s) => Dismissible(
                          key: ValueKey('session-${s.sessionId}'),
                          direction: DismissDirection.startToEnd,
                          background: Container(
                            alignment: Alignment.centerLeft,
                            padding: const EdgeInsets.symmetric(horizontal: 20),
                            color: Theme.of(ctx).colorScheme.errorContainer,
                            child: Row(
                              children: [
                                Icon(
                                  Icons.delete_outline_rounded,
                                  color: Theme.of(
                                    ctx,
                                  ).colorScheme.onErrorContainer,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'Hapus',
                                  style: TextStyle(
                                    color: Theme.of(
                                      ctx,
                                    ).colorScheme.onErrorContainer,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          confirmDismiss: (_) async {
                            try {
                              await _client
                                  .deleteSession(s.sessionId)
                                  .timeout(const Duration(seconds: 15));
                              if (ctx.mounted) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  const SnackBar(
                                    content: Text('Sesi dihapus dari server'),
                                    duration: Duration(seconds: 2),
                                  ),
                                );
                              }
                            } catch (e) {
                              if (ctx.mounted) {
                                ScaffoldMessenger.of(ctx).showSnackBar(
                                  SnackBar(
                                    content: Text(
                                      'Gagal hapus sesi: $e - sesi tetap di daftar',
                                    ),
                                    backgroundColor: Theme.of(
                                      ctx,
                                    ).colorScheme.error,
                                  ),
                                );
                              }
                              return false; // jangan hilang palsu dari tampilan
                            }
                            if (ctx.mounted) {
                              setModalState(() {
                                local.removeWhere(
                                  (x) => x.sessionId == s.sessionId,
                                );
                              });
                            }
                            try {
                              await ChatStore.deleteSession(s.sessionId);
                            } catch (_) {}
                            if (_sessionId == s.sessionId && mounted) {
                              setState(() {
                                _sessionId = null;
                                _entries.clear();
                                _status = 'Sesi dihapus dari riwayat';
                              });
                              _settings.lastSessionId = '';
                              await _settings.save();
                            }
                            return true;
                          },
                          onDismissed: (_) {},
                          child: ListTile(
                            leading: Container(
                              width: 36,
                              height: 36,
                              decoration: BoxDecoration(
                                color: Theme.of(
                                  ctx,
                                ).colorScheme.surfaceContainerHighest,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: const Icon(
                                Icons.chat_bubble_outline_rounded,
                                size: 18,
                              ),
                            ),
                            title: Text(
                              s.title ?? s.sessionId,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            subtitle: Text(
                              s.updatedAt ?? s.cwd,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            trailing: _sessionId == s.sessionId
                                ? Icon(
                                    Icons.check_circle_rounded,
                                    color: Theme.of(ctx).colorScheme.primary,
                                    size: 18,
                                  )
                                : const Icon(
                                    Icons.chevron_left_rounded,
                                    size: 18,
                                  ),
                            onTap: () => Navigator.pop(ctx, s),
                          ),
                        ),
                      ),
                    const SizedBox(height: 8),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    if (selected == null || !mounted) return;
    if (_sessionId == selected.sessionId && _entries.isNotEmpty) return;

    if (!_client.supportsLoadSession) {
      _setStatus(
        'Server tidak mendukung memuat sesi lama (loadSession)',
        isError: true,
      );
      return;
    }

    setState(() {
      _busy = true;
      _status = 'Memuat riwayat sesi...';
      _entries.clear();
      _sessionId = selected.sessionId;
    });

    // Dari DB lokal: instan tanpa replay server.
    var fromLocal = false;
    try {
      fromLocal = await _loadEntriesFromLocal(selected.sessionId);
    } catch (_) {}
    if (fromLocal) {
      _settings.lastSessionId = selected.sessionId;
      await _settings.save();
      if (!mounted) return;
      setState(() => _status = 'Sesi dimuat (lokal)');
      _jumpToLatestInstant();
      setState(() => _busy = false);
      return;
    }

    try {
      await _client.loadSession(
        selected.sessionId,
        selected.cwd.isNotEmpty ? selected.cwd : _settings.cwd,
      );
      _settings.lastSessionId = selected.sessionId;
      await _settings.save();
      if (!mounted) return;
      // Riwayat bukan streaming: buka semua lipatan jawaban.
      for (final e in _entries) {
        if (e is _AssistantMsg) e.expanded = true;
      }
      setState(() {
        _status = 'Sesi dimuat: ';
      });
      _scrollToBottom(force: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _entries.add(_InfoMsg('Gagal memuat sesi: $e', isError: true));
        _status = 'Gagal memuat sesi';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
      _flushStreamNow();
    }
  }

  Future<void> _openSettings() async {
    final saved = await Navigator.push<bool>(
      context,
      MaterialPageRoute(
        builder: (_) => SettingsScreen(
          settings: _settings,
          discoverModels: _discoverModels,
          onApplyModel: _applyModel,
        ),
      ),
    );
    if (saved == true) {
      await _reconnect();
    }
  }

  /// Buka katalog plugin (tab Extension memakai daftar extension bawaan).
  Future<void> _openPluginCatalog() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => PluginScreen(
          onInstall: _installPluginFromCatalog,
          onInstallPreset: _installPreset,
          extensionTab: _ExtensionSheet(
            enabled: _extEnabled,
            onToggle: _toggleExtension,
          ),
        ),
      ),
    );
  }

  /// Buka pengelola job terjadwal (goose schedule).
  Future<void> _openScheduler() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SchedulerScreen(
          onCommand: _runVmCommand,
          onCommandWithResult: _runVmCommandWithResult,
        ),
      ),
    );
  }
  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  // ---------------------------------------------------------------------------
  // UI
  // ---------------------------------------------------------------------------

  /// True di Windows/macOS/Linux (bukan web, bukan Android/iOS).
  /// Dipakai untuk memilih layout desktop (sidebar + area chat) vs mobile.
  bool _isDesktopLayout() =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  Color _statusColor() {
    if (_client.isConnected) return const Color(0xFF7EE081);
    if (_connecting) return Colors.orangeAccent;
    return Colors.redAccent;
  }

  /// Label status singkat ala topbar desktop: hidup / menyambung / terputus.
  String _statusLabel() {
    if (_client.isConnected) return 'hidup';
    if (_connecting) return 'menyambung...';
    return 'terputus';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (_isDesktopLayout()) {
      return _buildDesktopScaffold(theme);
    }
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: const Text(
          'Goose Aye',
          style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700),
        ),
        actions: [
          IconButton(
            tooltip: _client.isConnected
                ? 'Terhubung - ketuk untuk sambung ulang'
                : 'Sambung ulang',
            onPressed: _connecting ? null : _reconnect,
            icon: Stack(
              clipBehavior: Clip.none,
              children: [
                const Icon(Icons.sync, size: 22),
                Positioned(
                  right: -1,
                  top: -1,
                  child: Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: _statusColor(),
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: Theme.of(context).colorScheme.surface,
                        width: 1.5,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Plugin (katalog)',
            onPressed: _openPluginCatalog,
            icon: const Icon(Icons.widgets_outlined),
          ),
          IconButton(
            tooltip: 'Scheduler (job terjadwal)',
            onPressed: _openScheduler,
            icon: const Icon(Icons.schedule_outlined),
          ),
          IconButton(
            tooltip: 'Sesi baru',
            onPressed: _newChat,
            icon: const Icon(Icons.add_comment_outlined),
          ),
          PopupMenuButton<String>(
            tooltip: 'Lainnya',
            icon: const Icon(Icons.more_vert),
            onSelected: (v) {
              if (v == 'hist') _openSessions();
              if (v == 'set') _openSettings();
              if (v == 'ppt') _newPresentation();
              if (v == 'uirepl') _newUiReplication();
              if (v == 'cari') _searchInChat();
            },
            itemBuilder: (ctx) => const [
              PopupMenuItem(
                value: 'ppt',
                child: Row(
                  children: [
                    Icon(Icons.slideshow_outlined, size: 20),
                    SizedBox(width: 12),
                    Text('Buat Presentasi'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'uirepl',
                child: Row(
                  children: [
                    Icon(Icons.web_asset_outlined, size: 20),
                    SizedBox(width: 12),
                    Text('UI Replication'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'cari',
                child: Row(
                  children: [
                    Icon(Icons.search, size: 20),
                    SizedBox(width: 12),
                    Text('Cari di chat ini'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'hist',
                child: Row(
                  children: [
                    Icon(Icons.history, size: 20),
                    SizedBox(width: 12),
                    Text('Riwayat sesi'),
                  ],
                ),
              ),
              PopupMenuItem(
                value: 'set',
                child: Row(
                  children: [
                    Icon(Icons.settings_outlined, size: 20),
                    SizedBox(width: 12),
                    Text('Pengaturan'),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
      body: _buildBodyContent(theme),
    );
  }

  // ---------------------------------------------------------------------------
  // Layout DESKTOP: sidebar kiri (ala VS Code) + area chat di kanan.
  // Tampilan mobile tidak berubah sama sekali (keluar di atas lewat
  // early-return sebelum Scaffold mobile dibangun).
  // ---------------------------------------------------------------------------

  Widget _buildDesktopScaffold(ThemeData theme) {
    return Scaffold(
      body: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildDesktopSidebar(theme),
          Expanded(
            child: Column(
              children: [
                _buildDesktopTopBar(theme),
                Expanded(child: _buildBodyContent(theme)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDesktopTopBar(ThemeData theme) {
    final canBack = _sessionId != null || _entries.isNotEmpty;
    return Container(
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: Border(
          bottom: BorderSide(
            color: theme.colorScheme.outlineVariant.withOpacity(0.35),
          ),
        ),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: _panel != null ? 'Tutup panel' : 'Kembali (sesi baru)',
            onPressed: _panel != null
                ? _closePanel
                : (canBack ? _newChat : null),
            icon: Icon(
              _panel != null ? Icons.close_rounded : Icons.arrow_back_rounded,
              size: 20,
            ),
            visualDensity: VisualDensity.compact,
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Text(
              _panelTitle() ??
                  (_sessionId == null
                      ? 'Goose Aye'
                      : (_entries.isNotEmpty &&
                            _entries.first is _UserMsg &&
                            (_entries.first as _UserMsg).text.isNotEmpty)
                      ? (_entries.first as _UserMsg).text
                      : 'Goose Aye'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w500,
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerHighest.withOpacity(
                0.55,
              ),
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: theme.colorScheme.outlineVariant.withOpacity(0.35),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: _statusColor(),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  _statusLabel(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Judul panel yang sedang terbuka (null = tampilan chat biasa).
  String? _panelTitle() {
    switch (_panel) {
      case 'plugin':
        return 'Plugin';
      case 'scheduler':
        return 'Scheduler';
      case 'settings':
        return 'Pengaturan';
      case 'ppt':
        return 'Buat Presentasi';
      case 'uirepl':
        return 'UI Replication';
      case 'terminal':
        return 'Terminal';
      case 'history':
        return 'Riwayat Sesi';
      case 'searchInChat':
        return 'Cari di chat ini';
      default:
        return null;
    }
  }

  Widget _buildDesktopSidebar(ThemeData theme) {
    return Container(
      width: 264,
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerLowest,
        border: Border(
          right: BorderSide(
            color: theme.colorScheme.outlineVariant.withOpacity(0.55),
          ),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 14, 10, 12),
            child: Row(
              children: [
                Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer.withOpacity(0.6),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: const Center(
                    child: Text('ðŸª¿', style: TextStyle(fontSize: 18)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Goose Aye',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                      letterSpacing: 0.2,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _desktopSidebarButton(
                  theme,
                  icon: Icons.add_comment_outlined,
                  label: 'Sesi Baru',
                  onTap: _newChat,
                ),
                _desktopSidebarButton(
                  theme,
                  icon: Icons.widgets_outlined,
                  label: 'Plugin',
                  onTap: () => _openPanel('plugin'),
                  active: _panel == 'plugin',
                ),
                _desktopSidebarButton(
                  theme,
                  icon: Icons.schedule_outlined,
                  label: 'Scheduler',
                  onTap: () => _openPanel('scheduler'),
                  active: _panel == 'scheduler',
                ),
                _desktopSidebarButton(
                  theme,
                  icon: Icons.slideshow_outlined,
                  label: 'Presentasi',
                  onTap: () => _openStudioInNewChat('ppt'),
                  active: _panel == 'ppt',
                ),
                _desktopSidebarButton(
                  theme,
                  icon: Icons.web_asset_outlined,
                  label: 'UI Replication',
                  onTap: () => _openStudioInNewChat('uirepl'),
                  active: _panel == 'uirepl',
                ),
                _desktopSidebarButton(
                  theme,
                  icon: Icons.terminal_rounded,
                  label: 'Terminal',
                  onTap: () => _openPanel('terminal'),
                  active: _panel == 'terminal',
                ),
                _desktopSidebarButton(
                  theme,
                  icon: Icons.settings_outlined,
                  label: 'Pengaturan',
                  onTap: () => _openPanel('settings'),
                  active: _panel == 'settings',
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(2, 4, 2, 6),
                  child: TextField(
                    controller: _sidebarSearchCtrl,
                    style: theme.textTheme.bodySmall,
                    decoration: InputDecoration(
                      hintText: 'Cari sesi...',
                      hintStyle: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      prefixIcon: const Icon(Icons.search, size: 16),
                      prefixIconConstraints: const BoxConstraints(
                        minWidth: 32,
                        minHeight: 32,
                      ),
                      isDense: true,
                      contentPadding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 8,
                      ),
                      filled: true,
                      fillColor: theme.colorScheme.surfaceContainerHighest
                          .withOpacity(0.35),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(8),
                        borderSide: BorderSide.none,
                      ),
                    ),
                    onChanged: (v) => setState(() => _sidebarQuery = v),
                  ),
                ),
                _desktopSidebarButton(
                  theme,
                  icon: Icons.history,
                  label: 'Riwayat Sesi',
                  onTap: () => _openPanel('history'),
                  active: _panel == 'history',
                ),
                _desktopSidebarButton(
                  theme,
                  icon: Icons.search,
                  label: 'Cari di chat ini',
                  onTap: () => _openPanel('searchInChat'),
                  active: _panel == 'searchInChat',
                ),
              ],
            ),
          ),
          // Daftar sesi: HARI INI / LAMA (di bawah menu).
          Expanded(child: _buildDesktopSessionList(theme)),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 9, 14, 11),
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(
                  color: theme.colorScheme.outlineVariant.withOpacity(0.35),
                ),
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 9,
                  height: 9,
                  decoration: BoxDecoration(
                    color: _statusColor(),
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    _statusLabel(),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                IconButton(
                  tooltip: 'Sambung ulang',
                  onPressed: _connecting ? null : _reconnect,
                  icon: const Icon(Icons.sync, size: 16),
                  visualDensity: VisualDensity.compact,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(
                    minWidth: 26,
                    minHeight: 26,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // -------------------------------------------------------------------------
  // Sidebar desktop: daftar sesi dari SQLite lokal, dikelompokkan
  // HARI INI / LAMA - struktur rapih ke bawah ala VS Code Explorer.
  // -------------------------------------------------------------------------
  /// Parse updatedAt dari server (ISO-8601) atau DB (millis) -> millis.
  int _parseUpdatedAt(Object? v) {
    if (v is int) return v;
    final s = (v ?? '').toString();
    final n = int.tryParse(s);
    if (n != null) return n;
    final dt = DateTime.tryParse(s);
    return dt?.millisecondsSinceEpoch ?? 0;
  }

  Future<void> _reloadSidebarSessions() async {
    if (!_isDesktopLayout()) return;
    // 1) Server: semua sesi (hari ini + lama) kalau capability ada.
    List<_SidebarSession> items = const [];
    if (_client.isConnected && _client.supportsSessionList) {
      try {
        final remote = await _client
            .listSessions(cwd: _settings.cwd)
            .timeout(const Duration(seconds: 20));
        items = remote
            .map(
              (s) => _SidebarSession(
                id: s.sessionId,
                title: s.title ?? '',
                updatedAt: _parseUpdatedAt(s.updatedAt),
              ),
            )
            .where((s) => s.id.isNotEmpty)
            .toList();
      } catch (_) {
        items = const [];
      }
    }
    // 2) Fallback / pelengkap: DB lokal (SQLite).
    if (items.isEmpty) {
      try {
        final rows = await ChatStore.listSessions();
        items = rows
            .map(
              (r) => _SidebarSession(
                id: (r['session_id'] ?? '').toString(),
                title: (r['title'] ?? '').toString(),
                updatedAt: _parseUpdatedAt(r['updated_at']),
              ),
            )
            .where((s) => s.id.isNotEmpty)
            .toList();
      } catch (_) {}
    }
    items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    if (!mounted) return;
    setState(() => _sidebarSessions = items);
  }

  Widget _buildDesktopSessionList(ThemeData theme) {
    final q = _sidebarQuery.trim().toLowerCase();
    final all = _sidebarSessions
        .where(
          (s) =>
              q.isEmpty ||
              s.title.toLowerCase().contains(q) ||
              s.id.toLowerCase().contains(q),
        )
        .toList();
    if (all.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
        child: Text(
          q.isEmpty
              ? 'Belum ada sesi. Tulis prompt pertama untuk mulai.'
              : 'Sesi tidak ditemukan.',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      );
    }

    // Kelompok: HARI INI (updated_at >= awal hari ini) / LAMA.
    final now = DateTime.now();
    final todayStart = DateTime(
      now.year,
      now.month,
      now.day,
    ).millisecondsSinceEpoch;
    final today = <_SidebarSession>[];
    final older = <_SidebarSession>[];
    for (final s in all) {
      (s.updatedAt >= todayStart ? today : older).add(s);
    }

    final children = <Widget>[];
    void addGroup(String label, List<_SidebarSession> items) {
      if (items.isEmpty) return;
      children.add(
        Padding(
          padding: const EdgeInsets.fromLTRB(6, 8, 0, 4),
          child: Row(
            children: [
              Icon(
                Icons.expand_more,
                size: 14,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 2),
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                  letterSpacing: 0.6,
                  fontWeight: FontWeight.w500,
                ),
              ),
              const SizedBox(width: 6),
              Text(
                '${items.length}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      );
      for (final s in items) {
        final active = _sessionId == s.id;
        children.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 2),
            child: Material(
              color: active
                  ? theme.colorScheme.primaryContainer.withOpacity(0.35)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(8),
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => _openSidebarSession(s),
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 7,
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.chat_bubble_outline_rounded,
                        size: 14,
                        color: active
                            ? theme.colorScheme.primary
                            : theme.colorScheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.title.isEmpty ? s.id : s.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: active
                                ? FontWeight.w600
                                : FontWeight.w400,
                            color: active
                                ? theme.colorScheme.primary
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        );
      }
    }

    addGroup('HARI INI', today);
    addGroup('LAMA', older);

    return ListView(
      padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
      children: children,
    );
  }

  Future<void> _openSidebarSession(_SidebarSession s) async {
    if (_sessionId == s.id && _entries.isNotEmpty) return;
    if (!_client.isConnected) {
      _setStatus('Belum terhubung', isError: true);
      return;
    }
    if (!_client.supportsLoadSession) {
      _setStatus(
        'Server tidak mendukung memuat sesi lama (loadSession)',
        isError: true,
      );
      return;
    }
    setState(() {
      _busy = true;
      _status = 'Memuat riwayat sesi...';
      _entries.clear();
      _sessionId = s.id;
    });
    // Dari DB lokal: instan tanpa replay server.
    var fromLocal = false;
    try {
      fromLocal = await _loadEntriesFromLocal(s.id);
    } catch (_) {}
    if (fromLocal) {
      _settings.lastSessionId = s.id;
      await _settings.save();
      if (!mounted) return;
      setState(() => _status = 'Sesi dimuat (lokal)');
      _jumpToLatestInstant();
      setState(() => _busy = false);
      _reloadSidebarSessions();
      return;
    }
    try {
      await _client.loadSession(s.id, _settings.cwd);
      _settings.lastSessionId = s.id;
      await _settings.save();
      if (!mounted) return;
      for (final e in _entries) {
        if (e is _AssistantMsg) e.expanded = true;
      }
      setState(() => _status = 'Sesi dimuat');
      _scrollToBottom(force: true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _entries.add(_InfoMsg('Gagal memuat sesi: $e', isError: true));
        _status = 'Gagal memuat sesi';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
      _flushStreamNow();
    }
    _reloadSidebarSessions();
  }

  Widget _desktopSidebarButton(
    ThemeData theme, {
    required IconData icon,
    required String label,
    required VoidCallback onTap,
    bool active = false,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Material(
        color: active
            ? theme.colorScheme.primaryContainer.withOpacity(0.35)
            : Colors.transparent,
        borderRadius: BorderRadius.circular(10),
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
            child: Row(
              children: [
                Icon(
                  icon,
                  size: 18,
                  color: active
                      ? theme.colorScheme.primary
                      : theme.colorScheme.onSurfaceVariant,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: active ? FontWeight.w600 : FontWeight.w400,
                      color: active ? theme.colorScheme.primary : null,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Isi area kanan (status bar + daftar chat + composer) - dipakai bersama
  /// oleh layout mobile dan desktop supaya perilaku streaming/markdown sama.
  Widget _buildBodyContent(ThemeData theme) {
    // Panel inline (menu sidebar) tampil di area konten, sidebar tetap tampak.
    final panel = _panel != null ? _buildPanel(theme) : null;
    if (panel != null) {
      return KeyedSubtree(key: ValueKey('panel-$_panel'), child: panel);
    }
    return DropTarget(
      onDragDone: (details) {
        setState(() => _dragging = false);
        _addDroppedFiles(details.files);
      },
      onDragEntered: (_) => setState(() => _dragging = true),
      onDragExited: (_) => setState(() => _dragging = false),
      child: Column(
        children: [
          AnimatedSize(
            duration: const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: (_statusVisible || _statusIsError)
                ? GestureDetector(
                    onTap: () => setState(() => _statusVisible = false),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest
                            .withOpacity(0.45),
                        border: Border(
                          bottom: BorderSide(
                            color: theme.colorScheme.outlineVariant.withOpacity(
                              0.35,
                            ),
                          ),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              _status,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            Icons.close_rounded,
                            size: 14,
                            color: theme.colorScheme.onSurfaceVariant
                                .withOpacity(0.6),
                          ),
                        ],
                      ),
                    ),
                  )
                : const SizedBox(width: double.infinity, height: 0),
          ),
          Expanded(
            child: _entries.isEmpty
                ? _buildEmptyState(theme)
                : Stack(
                    children: [
                      NotificationListener<ScrollUpdateNotification>(
                        onNotification: (notification) {
                          if (notification.dragDetails != null) {
                            FocusManager.instance.primaryFocus?.unfocus();
                          }
                          return false;
                        },
                        child: _SmoothWheel(
                          controller: _scroll,
                          child: ListView.builder(
                            cacheExtent: 600,
                            addAutomaticKeepAlives: false,
                            controller: _scroll,
                            padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
                            itemCount:
                                _entries.length +
                                ((_hasMoreHistory || _loadingOlder) ? 1 : 0),
                            itemBuilder: (context, i) {
                              if ((_hasMoreHistory || _loadingOlder) &&
                                  i == 0) {
                                return _buildOlderIndicator();
                              }
                              final e =
                                  _entries[(_hasMoreHistory || _loadingOlder)
                                      ? i - 1
                                      : i];
                              final w = _buildEntry(e);
                              if (e is _UserMsg) {
                                return KeyedSubtree(
                                  key: GlobalObjectKey(e),
                                  child: w,
                                );
                              }
                              return w;
                            },
                          ),
                        ),
                      ),
                      if (_navTarget != null)
                        Positioned(
                          top: 6,
                          left: 14,
                          right: 76,
                          child: _buildQuestionNavigator(theme),
                        ),
                      Positioned(
                        right: 14,
                        bottom: 12,
                        child: IgnorePointer(
                          ignoring: !_showJumpToBottom,
                          child: AnimatedScale(
                            scale: _showJumpToBottom ? 1 : 0,
                            duration: const Duration(milliseconds: 180),
                            curve: Curves.easeOutBack,
                            alignment: Alignment.bottomRight,
                            child: AnimatedOpacity(
                              opacity: _showJumpToBottom ? 1 : 0,
                              duration: const Duration(milliseconds: 180),
                              child: FloatingActionButton.small(
                                heroTag: 'jumpToBottom',
                                tooltip: 'Ke pesan terbaru',
                                onPressed: _showJumpToBottom
                                    ? _jumpToBottom
                                    : null,
                                child: const Icon(
                                  Icons.keyboard_arrow_down_rounded,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      if (_dragging)
                        Positioned.fill(
                          child: Container(
                            color: theme.colorScheme.primary.withOpacity(0.12),
                            alignment: Alignment.center,
                            child: Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 22,
                                vertical: 16,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surface.withOpacity(
                                  0.95,
                                ),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: theme.colorScheme.primary,
                                  width: 2,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.download_rounded,
                                    color: theme.colorScheme.primary,
                                  ),
                                  const SizedBox(width: 10),
                                  Flexible(
                                    child: Text(
                                      'Lepaskan file di sini untuk dilampirkan',
                                      style: theme.textTheme.titleSmall,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
          _buildComposer(theme),
        ],
      ),
    );
  }

  Widget _buildQuestionNavigator(ThemeData theme) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: () {
          final ctx = GlobalObjectKey(_navTarget!).currentContext;
          if (ctx == null) return;
          Scrollable.ensureVisible(
            ctx,
            alignment: 0.02,
            duration: const Duration(milliseconds: 350),
            curve: Curves.easeOutCubic,
          );
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withOpacity(0.96),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withOpacity(0.45),
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.25),
                blurRadius: 10,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            children: [
              Icon(
                Icons.arrow_upward_rounded,
                size: 14,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _questionTitle(_navTarget!),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  String _streamPreview(String text) {
    final t = text.trim().replaceAll('\n', ' ');
    if (t.isEmpty) return 'sedang menulis...';
    return t.length > 60 ? '...' + t.substring(t.length - 60) : t;
  }

  Widget _buildEmptyState(ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 72,
              height: 72,
              decoration: BoxDecoration(
                color: theme.colorScheme.primaryContainer.withOpacity(0.5),
                borderRadius: BorderRadius.circular(22),
              ),
              child: const Center(
                child: Text('ðŸ¦†', style: TextStyle(fontSize: 36)),
              ),
            ),
            const SizedBox(height: 16),
            Text(
              _sessionId == null ? 'Mulai chat dengan Goose' : 'Memuat sesi...',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              'Hasil chat tampil rapi: markdown, diagram alur, link, PDF, Word, Excel, dan PPT bisa dibuka langsung.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                height: 1.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Paste dari clipboard: gambar (png/jpeg) langsung jadi attachment
  /// (seperti goose desktop); selain itu teks disisipkan di kursor.
  Future<void> _pasteFromClipboard() async {
    // 1) Coba baca GAMBAR dari clipboard (Windows: CF_DIB -> PNG).
    try {
      final bytes = readClipboardImagePng();
      if (bytes != null && bytes.isNotEmpty) {
        final f = File(
          '${Directory.systemTemp.path}'
          '/paste-${DateTime.now().millisecondsSinceEpoch}.png',
        );
        await f.writeAsBytes(bytes, flush: true);
        if (!mounted) return;
        setState(() {
          _attachments.add(
            _Attachment(
              name: f.uri.pathSegments.last,
              path: f.path,
              mime: 'image/png',
              bytes: bytes,
              isImage: true,
            ),
          );
        });
        _setStatus('Gambar dari clipboard dilampirkan');
        return;
      }
    } catch (_) {}
    // 1b) Mobile (iOS/Android): baca gambar dari clipboard via pasteboard.
    if (Platform.isIOS || Platform.isAndroid) {
      try {
        final mbytes = await Pasteboard.image;
        if (mbytes != null && mbytes.isNotEmpty) {
          final f = File(
            '${Directory.systemTemp.path}'
            '/paste-${DateTime.now().millisecondsSinceEpoch}.png',
          );
          await f.writeAsBytes(mbytes, flush: true);
          if (!mounted) return;
          setState(() {
            _attachments.add(
              _Attachment(
                name: f.uri.pathSegments.last,
                path: f.path,
                mime: 'image/png',
                bytes: mbytes,
                isImage: true,
              ),
            );
          });
          _setStatus('Gambar dari clipboard dilampirkan');
          return;
        }
      } catch (_) {}
    }
    // 2) Fallback: paste teks biasa di posisi kursor.
    final t = await readClipboardText();
    if (t == null || t.isEmpty) return;
    try {
      final sel = _input.selection;
      final base = sel.baseOffset < 0 ? _input.text.length : sel.baseOffset;
      final extent = sel.extentOffset < 0
          ? _input.text.length
          : sel.extentOffset;
      final start = base < extent ? base : extent;
      final end = base < extent ? extent : base;
      _input.value = TextEditingValue(
        text: _input.text.replaceRange(start, end, t),
        selection: TextSelection.collapsed(offset: start + t.length),
      );
    } catch (_) {}
  }

  Widget _buildComposer(ThemeData theme) {
    return SafeArea(
      top: false,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          border: Border(
            top: BorderSide(
              color: theme.colorScheme.outlineVariant.withOpacity(0.25),
            ),
          ),
        ),
        child: Container(
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withOpacity(0.45),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withOpacity(0.25),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (_promptQueue.isNotEmpty) _buildQueueStrip(theme),
              if (_attachments.isNotEmpty) _buildPendingAttachments(theme),
              Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  IconButton(
                    tooltip: 'Lampirkan file / foto',
                    onPressed: _busy || _connecting ? null : _pickAttachment,
                    icon: Icon(
                      Icons.attach_file_rounded,
                      color: theme.colorScheme.primary,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                  Expanded(
                    child: CallbackShortcuts(
                      bindings: {
                        const SingleActivator(
                          LogicalKeyboardKey.keyV,
                          control: true,
                        ): _pasteFromClipboard,
                        const SingleActivator(
                          LogicalKeyboardKey.keyV,
                          meta: true,
                        ): _pasteFromClipboard,
                      },
                      child: Actions(
                        actions: {
                          // Override Ctrl+V bawaan EditableText (yang cuma
                          // paste teks) supaya gambar clipboard tetap kebaca.
                          PasteTextIntent: CallbackAction<PasteTextIntent>(
                            onInvoke: (_) {
                              _pasteFromClipboard();
                              return null;
                            },
                          ),
                        },
                        child: TextField(
                          controller: _input,
                          focusNode: _inputFocus,
                          minLines: 1,
                          maxLines: 6,
                          enabled: !_connecting,
                          textInputAction: _isDesktopLayout()
                              ? TextInputAction.send
                              : TextInputAction.newline,
                          onSubmitted: _isDesktopLayout()
                              ? (_) => _send()
                              : null,
                          onEditingComplete: _isDesktopLayout() ? () {} : null,
                          decoration: const InputDecoration(
                            hintText: 'Tulis prompt untuk Goose...',
                            border: InputBorder.none,
                            isDense: true,
                            contentPadding: EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 10,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  if (_busy) ...[
                    IconButton.filled(
                      tooltip: 'Kirim ke antrian (diproses setelah turn ini)',
                      onPressed: _connecting ? null : _send,
                      icon: const Icon(Icons.playlist_add_rounded),
                    ),
                    const SizedBox(width: 4),
                    IconButton.filled(
                      tooltip: 'Stop',
                      onPressed: _stop,
                      icon: const Icon(Icons.stop_rounded),
                    ),
                  ] else
                    IconButton.filled(
                      tooltip: 'Kirim',
                      onPressed: _connecting ? null : _send,
                      icon: const Icon(Icons.arrow_upward_rounded),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Strip antrian prompt: n chip "1. teks..." (tap untuk hapus).
  Widget _buildQueueStrip(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, right: 4, bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.playlist_play_rounded,
                size: 16,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 4),
              Text(
                'Antrian (${_promptQueue.length}) - dikirim otomatis setelah '
                'turn ini',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < _promptQueue.length; i++)
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest.withOpacity(
                    0.5,
                  ),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: theme.colorScheme.outlineVariant.withOpacity(0.3),
                  ),
                ),
                child: Row(
                  children: [
                    Text(
                      '${i + 1}.',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _promptQueue[i].text.isEmpty
                            ? '(lampiran)'
                            : _promptQueue[i].text,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelMedium,
                      ),
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(6),
                      onTap: () => _removeQueued(i),
                      child: Padding(
                        padding: const EdgeInsets.all(4),
                        child: Icon(
                          Icons.close_rounded,
                          size: 15,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildPendingAttachments(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.only(left: 4, right: 4, bottom: 8),
      child: SizedBox(
        width: double.infinity,
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: _attachments.asMap().entries.map((entry) {
              final i = entry.key;
              final a = entry.value;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      width: a.isImage ? 72 : 160,
                      height: 72,
                      padding: a.isImage
                          ? EdgeInsets.zero
                          : const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: theme.colorScheme.outlineVariant.withOpacity(
                            0.35,
                          ),
                        ),
                      ),
                      child: a.isImage && a.bytes != null
                          ? ClipRRect(
                              borderRadius: BorderRadius.circular(14),
                              child: Image.memory(a.bytes!, fit: BoxFit.cover),
                            )
                          : Row(
                              children: [
                                Container(
                                  width: 34,
                                  height: 34,
                                  decoration: BoxDecoration(
                                    color: theme.colorScheme.primaryContainer
                                        .withOpacity(0.6),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Icon(
                                    _fileIcon(a.ext),
                                    size: 18,
                                    color: theme.colorScheme.primary,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Column(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        a.name,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        a.ext.toUpperCase(),
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                    ),
                    Positioned(
                      top: -6,
                      right: -6,
                      child: InkWell(
                        onTap: () => setState(() => _attachments.removeAt(i)),
                        child: Container(
                          width: 22,
                          height: 22,
                          decoration: BoxDecoration(
                            color: theme.colorScheme.surfaceContainerHighest,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: theme.colorScheme.outlineVariant
                                  .withOpacity(0.4),
                            ),
                          ),
                          child: const Icon(Icons.close_rounded, size: 14),
                        ),
                      ),
                    ),
                  ],
                ),
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  IconData _fileIcon(String ext) {
    switch (ext) {
      case 'pdf':
        return Icons.picture_as_pdf_outlined;
      case 'md':
      case 'txt':
      case 'log':
        return Icons.notes_rounded;
      case 'doc':
      case 'docx':
        return Icons.description_outlined;
      case 'xls':
      case 'xlsx':
      case 'csv':
        return Icons.table_chart_outlined;
      case 'ppt':
      case 'pptx':
        return Icons.slideshow_outlined;
      case 'html':
      case 'xml':
      case 'json':
        return Icons.code_rounded;
      default:
        return Icons.insert_drive_file_outlined;
    }
  }

  Widget _buildEntry(_Entry e) {
    if (e is _UserMsg) return _buildUserBubble(e);
    if (e is _AssistantMsg) return _buildAssistantBubble(e);
    if (e is _ThoughtMsg) return _buildThought(e);
    if (e is _ToolEntry) return _buildToolEntry(e);
    if (e is _InfoMsg) return _buildInfo(e);
    return const SizedBox.shrink();
  }

  Widget _buildUserBubble(_UserMsg e) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 6, bottom: 10),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.end,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Flexible(
            child: GestureDetector(
              onLongPress: () => _copyText(e.text),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 10,
                ),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(18),
                    topRight: Radius.circular(18),
                    bottomLeft: Radius.circular(18),
                    bottomRight: Radius.circular(6),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (e.attachments.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: e.attachments.map((a) {
                            if (a.isImage && a.bytes != null) {
                              return ClipRRect(
                                borderRadius: BorderRadius.circular(12),
                                child: Image.memory(
                                  a.bytes!,
                                  width: 160,
                                  height: 120,
                                  fit: BoxFit.cover,
                                  gaplessPlayback: true,
                                ),
                              );
                            }
                            return Container(
                              constraints: const BoxConstraints(maxWidth: 220),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 8,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.surface.withOpacity(
                                  0.35,
                                ),
                                borderRadius: BorderRadius.circular(12),
                                border: Border.all(
                                  color: theme.colorScheme.onPrimaryContainer
                                      .withOpacity(0.12),
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    _fileIcon(a.ext),
                                    size: 16,
                                    color: theme.colorScheme.onPrimaryContainer,
                                  ),
                                  const SizedBox(width: 8),
                                  Flexible(
                                    child: Text(
                                      a.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: theme.textTheme.labelMedium
                                          ?.copyWith(
                                            color: theme
                                                .colorScheme
                                                .onPrimaryContainer,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            );
                          }).toList(),
                        ),
                      ),
                    if (e.text.isNotEmpty)
                      SelectableText(
                        e.text,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                          fontSize: 15.5,
                          height: 1.55,
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          CircleAvatar(
            radius: 14,
            backgroundColor: theme.colorScheme.secondaryContainer.withOpacity(
              0.8,
            ),
            child: Icon(
              Icons.person_outline_rounded,
              size: 16,
              color: theme.colorScheme.onSecondaryContainer,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAssistantBubble(_AssistantMsg e) {
    final theme = Theme.of(context);
    final links = extractUrls(e.text);
    final filePaths = extractFilePaths(e.text);
    return Padding(
      padding: const EdgeInsets.only(top: 4, bottom: 12),
      child: GestureDetector(
        onLongPress: () => _copyText(e.text),
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHigh.withOpacity(0.9),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(6),
              topRight: Radius.circular(18),
              bottomLeft: Radius.circular(18),
              bottomRight: Radius.circular(18),
            ),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withOpacity(0.28),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: () => setState(() {
                  e.expanded = !e.expanded;
                  e.userToggled = true;
                }),
                child: Row(
                  children: [
                    Container(
                      width: 22,
                      height: 22,
                      margin: const EdgeInsets.only(right: 6),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.primaryContainer.withOpacity(
                          0.8,
                        ),
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: const Center(
                        child: Text('??', style: TextStyle(fontSize: 12)),
                      ),
                    ),
                    Text(
                      'Goose',
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.primary,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (_busy && identical(e, _entries.last)) ...[
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: theme.colorScheme.primary,
                        ),
                      ),
                    ],
                    const Spacer(),
                    if (!e.expanded)
                      Flexible(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: Text(
                            _streamPreview(e.text),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                              fontStyle: FontStyle.italic,
                            ),
                          ),
                        ),
                      ),
                    AnimatedRotation(
                      turns: e.expanded ? 0 : -0.25,
                      duration: const Duration(milliseconds: 180),
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 6),
                    InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _copyText(e.text),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          Icons.content_copy_rounded,
                          size: 15,
                          color: theme.colorScheme.onSurfaceVariant.withOpacity(
                            0.7,
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 8),
              // Accordion: saat dilipat, konten tidak dibangun sehingga
              // streaming tidak menggerakkan layout; saat dibuka,
              // AnimatedSize bikin pertumbuhannya halus di mata.
              AnimatedSize(
                duration: const Duration(milliseconds: 220),
                curve: Curves.easeOutCubic,
                alignment: Alignment.topCenter,
                child: e.expanded
                    ? Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _CachedMarkdown(text: e.text),
                          if (links.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            Divider(
                              height: 1,
                              color: theme.colorScheme.outlineVariant
                                  .withOpacity(0.3),
                            ),
                            const SizedBox(height: 10),
                            Text(
                              'Link & file',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.2,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: links
                                  .map((u) => _buildLinkChip(u))
                                  .toList(),
                            ),
                          ],
                          if (filePaths.isNotEmpty) ...[
                            if (links.isNotEmpty) const SizedBox(height: 10),
                            Text(
                              'File diubah',
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.2,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                for (final p in filePaths)
                                  _buildFileRow(theme, p),
                              ],
                            ),
                          ],
                        ],
                      )
                    : const SizedBox(width: double.infinity, height: 0),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLinkChip(String url) {
    final theme = Theme.of(context);
    final label = labelForUrl(url);
    return ActionChip(
      avatar: Icon(iconForUrl(url), size: 16, color: theme.colorScheme.primary),
      label: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 220),
        child: Text(label, overflow: TextOverflow.ellipsis),
      ),
      tooltip: url,
      onPressed: () => _showLinkActions(url),
      side: BorderSide(
        color: theme.colorScheme.outlineVariant.withOpacity(0.4),
      ),
      backgroundColor: theme.colorScheme.surfaceContainerHighest.withOpacity(
        0.35,
      ),
      visualDensity: VisualDensity.compact,
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
  }

  /// Baris file ala Antigravity: ikon + nama file + path redup, tap -> viewer
  /// VS Code (tab closeable).
  Widget _buildFileRow(ThemeData theme, String path) {
    final name = path.split(Platform.isWindows ? r'\' : '/').last;
    final dir = path.length > name.length
        ? path
              .substring(0, path.length - name.length)
              .replaceAll(RegExp(r'[\\/]+$'), '')
        : '';
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => FileViewerPage.open(context, path),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest.withOpacity(0.4),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withOpacity(0.35),
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.code_rounded,
                size: 16,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (dir.isNotEmpty)
                      Text(
                        dir,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontFamily: monoFontFamily(),
                          fontSize: 10.5,
                        ),
                      ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant.withOpacity(0.7),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _showLinkActions(String url) {
    final kind = classifyUrl(url);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Buka link',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  url,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                if (kind == LinkKind.pdf)
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.picture_as_pdf_outlined),
                    title: const Text('Buka PDF (viewer offline)'),
                    subtitle: const Text(
                      'Unduh + tampil tajam, jalan untuk IP lokal maupun tunnel',
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      openPdfLocally(context, url);
                    },
                  ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.download_rounded),
                  title: const Text('Unduh & simpan / bagikan'),
                  subtitle: Text(
                    kind == LinkKind.office
                        ? 'Simpan ke HP, buka dengan app Office (WPS/Word)'
                        : 'Simpan file ke HP atau kirim ke aplikasi lain',
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    downloadAndShare(context, url);
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(iconForUrl(url)),
                  title: Text(
                    kind == LinkKind.web
                        ? 'Buka di tampilan web'
                        : 'Buka di viewer',
                  ),
                  subtitle: Text(
                    kind == LinkKind.office
                        ? 'Dokumen Office (Word/Excel/PPT) dibuka via viewer'
                        : kind == LinkKind.pdf
                        ? 'PDF dibuka di viewer dalam aplikasi'
                        : 'Buka halaman web di dalam aplikasi',
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    openSmartLink(context, url);
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.open_in_browser_rounded),
                  title: const Text('Buka di browser'),
                  subtitle: const Text(
                    'Gunakan browser / aplikasi default di HP',
                  ),
                  onTap: () {
                    Navigator.pop(ctx);
                    openExternally(context, url);
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.content_copy_rounded),
                  title: const Text('Salin link'),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await Clipboard.setData(ClipboardData(text: url));
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('Link disalin')),
                      );
                    }
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildThought(_ThoughtMsg e) {
    final theme = Theme.of(context);
    final streaming = _busy && identical(e, _entries.last);
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 8),
      child: Container(
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withOpacity(0.35),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: theme.colorScheme.outlineVariant.withOpacity(0.2),
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => setState(() => e.expanded = !e.expanded),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(
                      Icons.psychology_outlined,
                      size: 18,
                      color: theme.colorScheme.secondary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      'Proses berpikir',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    if (streaming) ...[
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 12,
                        height: 12,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: theme.colorScheme.secondary,
                        ),
                      ),
                    ],
                    const Spacer(),
                    AnimatedRotation(
                      turns: e.expanded ? 0 : -0.25,
                      duration: const Duration(milliseconds: 180),
                      child: Icon(
                        Icons.keyboard_arrow_down_rounded,
                        size: 18,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                // Accordion: saat dilipat, teks yang terus streaming tidak
                // menggerakkan layout sama sekali (tinggi 0, tidak dibangun).
                AnimatedSize(
                  duration: const Duration(milliseconds: 220),
                  curve: Curves.easeOutCubic,
                  alignment: Alignment.topCenter,
                  child: e.expanded
                      ? Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: VscThinkingText(text: e.text),
                        )
                      : const SizedBox(width: double.infinity, height: 0),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildToolEntry(_ToolEntry e) {
    final theme = Theme.of(context);
    final c = e.call;
    final icon = switch (c.status) {
      'completed' => Icons.check_circle_rounded,
      'failed' || 'canceled' || 'cancelled' => Icons.error_rounded,
      _ => Icons.sync_rounded,
    };
    final color = switch (c.status) {
      'completed' => const Color(0xFF7EE081),
      'failed' || 'canceled' || 'cancelled' => Colors.redAccent,
      _ => Colors.orangeAccent,
    };
    final label = switch (c.status) {
      'completed' => 'selesai',
      'failed' => 'gagal',
      'canceled' || 'cancelled' => 'batal',
      _ => 'berjalan',
    };
    return Padding(
      padding: const EdgeInsets.only(top: 2, bottom: 6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withOpacity(0.3),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: theme.colorScheme.outlineVariant.withOpacity(0.2),
          ),
        ),
        child: Row(
          children: [
            Icon(icon, size: 16, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                c.title ?? c.name ?? c.toolCallId,
                style: theme.textTheme.bodySmall?.copyWith(
                  fontFamily: monoFontFamily(),
                ),
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: color.withOpacity(0.12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildInfo(_InfoMsg e) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
      child: Center(
        child: Text(
          e.text,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: e.isError
                ? theme.colorScheme.error
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }

  Future<void> _copyText(String text) async {
    await Clipboard.setData(ClipboardData(text: text));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Teks disalin'),
        duration: Duration(seconds: 1),
      ),
    );
  }
}

/// Cache widget markdown per versi teks: instance widget yang identik bikin
/// Flutter melewati rebuild subtree-nya, jadi markdown tidak di-parse ulang
/// setiap setState (fatal saat streaming/scroll).
class _CachedMarkdown extends StatefulWidget {
  const _CachedMarkdown({required this.text});

  final String text;

  @override
  State<_CachedMarkdown> createState() => _CachedMarkdownState();
}

class _CachedMarkdownState extends State<_CachedMarkdown> {
  Widget? _cached;
  String? _builtFor;

  @override
  Widget build(BuildContext context) {
    if (_builtFor != widget.text) {
      _builtFor = widget.text;
      _cached = MarkdownWithDiagrams(text: widget.text);
    }
    return _cached!;
  }
}

/// Scroll mouse-wheel lembut untuk desktop. Wheel bawaan Windows/macOS
/// melompat diskrit (terasa patah-patah); di sini delta wheel diubah jadi
/// animasi pendek easeOutCubic. Mobile (sentuh) langsung pass-through.
class _SmoothWheel extends StatefulWidget {
  const _SmoothWheel({required this.controller, required this.child});

  final ScrollController controller;
  final Widget child;

  @override
  State<_SmoothWheel> createState() => _SmoothWheelState();
}

class _SmoothWheelState extends State<_SmoothWheel> {
  double? _target;

  bool _desktop() =>
      !kIsWeb && (Platform.isWindows || Platform.isMacOS || Platform.isLinux);

  @override
  Widget build(BuildContext context) {
    if (!_desktop()) return widget.child;
    return Listener(
      onPointerDown: (_) => _target = null, // drag manual: reset target
      onPointerSignal: (event) {
        if (event is! PointerScrollEvent) return;
        final pos = widget.controller.position;
        if (!pos.hasPixels || !pos.hasContentDimensions) return;
        final step = event.scrollDelta.dy;
        if (step == 0) return;
        final start = _target ?? pos.pixels;
        final t = (start + step).clamp(0.0, pos.maxScrollExtent);
        _target = t;
        pos.animateTo(
          t,
          duration: const Duration(milliseconds: 170),
          curve: Curves.easeOutCubic,
        );
      },
      child: widget.child,
    );
  }
}
