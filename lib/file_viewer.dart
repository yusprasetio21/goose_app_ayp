/// Viewer file ala VS Code: tab-bar (bisa tutup per tab), syntax highlight
/// warna-warni (tema Dark+), gutter nomor baris, search dalam file (Ctrl+F
/// di desktop / icon 🔍 di mobile), copy isi file, dan sumber konten adaptif:
/// - Windows/desktop: baca file langsung (app jalan di VM yang sama).
/// - Mobile: ambil via agent goose (agentFetch -> sesi ACP karantina, tidak
///   menyentuh chat).
///
/// Path file yang disebut AI di chat otomatis di-linkify (lihat
/// [linkifyFilePaths]) dan diklik -> openSmartLink -> [FileViewerPage.open].
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, LogicalKeyboardKey;
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';
import 'package:share_plus/share_plus.dart';

import 'code_highlight.dart';

/// Ubah path file di teks menjadi link markdown file:// supaya bisa diklik.
String linkifyFilePaths(String text) {
  // Windows: C:\Users\...\main.dart
  final winRe = RegExp(r'[A-Za-z]:\\[\w\\ .\-]+\.\w{1,8}');
  // Unix/relatif: lib/main.dart (ekstensi dikenal, bukan bagian dari URL)
  final uniRe = RegExp(
    r'(?<![\w:/.-])(?<!\]\()[\w.\-]+(?:/[\w.\-]+)+\.'
    r'(?:dart|py|md|yaml|yml|json|js|ts|tsx|ps1|sh|txt|iss|xml|gradle|kts|html|'
    r'css|go|rs|java|toml|cfg|ini|swift|kt|sql|bat|cmd|properties|lock)(?![\w/])',
    caseSensitive: false,
  );

  // Jangan linkify di dalam code fence / inline code (kode tetap utuh).
  final codeRe = RegExp(r'```[\s\S]*?(?:```|$)|`[^`\n]*`');
  return text.splitMapJoin(
    codeRe,
    onMatch: (m) => m.group(0)!,
    onNonMatch: (seg) {
      var out = seg;
      out = out.replaceAllMapped(winRe, (m) => _wrap(m.group(0)!));
      out = out.replaceAllMapped(uniRe, (m) {
        final p = m.group(0)!;
        if (p.toLowerCase().startsWith('file')) return p;
        return _wrap(p);
      });
      return out;
    },
  );
}

String _wrap(String path) {
  final enc = Uri.encodeComponent(path.replaceAll('\\', '/'));
  return '[$path](file://$enc)';
}

/// Ambil daftar path file yang disebut di teks (urut kemunculan pertama,
/// unik). Dipakai untuk kartu "File diubah" ala Antigravity.
List<String> extractFilePaths(String text) {
  final winRe = RegExp(r'[A-Za-z]:\\[\w\\ .\-]+\.\w{1,8}');
  final uniRe = RegExp(
    r'(?<![\w:/.-])(?<!\]\()[\w.\-]+(?:/[\w.\-]+)+\.'
    r'(?:dart|py|md|yaml|yml|json|js|ts|tsx|ps1|sh|txt|iss|xml|gradle|kts|html|'
    r'css|go|rs|java|toml|cfg|ini|swift|kt|sql|bat|cmd|properties|lock)(?![\w/])',
    caseSensitive: false,
  );
  final seen = <String>{};
  final out = <String>[];
  void add(String p) {
    final k = p.replaceAll('\\', '/').toLowerCase();
    if (seen.add(k)) out.add(p);
  }

  void scan(String seg) {
    for (final m in winRe.allMatches(seg)) {
      add(m.group(0)!);
    }
    for (final m in uniRe.allMatches(seg)) {
      final p = m.group(0)!;
      final pl = p.toLowerCase();
      if (!pl.startsWith('file') && !pl.startsWith('http')) add(p);
    }
  }

  scan(text);
  // Hanya yang berada di dalam code fence / inline code (nanti digabung).
  final codeRe = RegExp(r'```[\s\S]*?(?:```|$)|`[^`\n]*`');
  for (final m in codeRe.allMatches(text)) {
    scan(m.group(0)!);
  }
  return out;
}

/// "file://C%3A%2FUsers%2F..." -> "C:\Users\..." (Windows) atau path biasa.
String? parseFileUrl(String url) {
  if (!url.toLowerCase().startsWith('file://')) return null;
  var p = Uri.decodeComponent(url.substring(7));
  if (p.startsWith('/')) p = p.substring(1); // file:///C:/... -> C:/...
  if (RegExp(r'^[A-Za-z]:/').hasMatch(p)) p = p.replaceAll('/', r'\');
  if (p.trim().isEmpty) return null;
  return p;
}

String _langOf(String path) {
  final e = path.contains('.') ? path.split('.').last.toLowerCase() : '';
  const map = {
    'dart': 'dart',
    'py': 'python',
    'js': 'javascript',
    'ts': 'typescript',
    'tsx': 'typescript',
    'md': 'markdown',
    'json': 'json',
    'yaml': 'yaml',
    'yml': 'yaml',
    'html': 'html',
    'css': 'css',
    'sh': 'bash',
    'ps1': 'powershell',
    'sql': 'sql',
    'go': 'go',
    'rs': 'rust',
    'java': 'java',
    'kt': 'kotlin',
    'swift': 'swift',
    'xml': 'xml',
    'toml': 'toml',
    'ini': 'ini',
  };
  return map[e] ?? e;
}

/// Ekstensi yang bukan teks (binary) -> tidak dibuka di editor, tapi kartu
/// info + tombol buka/simpan.
const _kBinaryExt = {
  'apk',
  'exe',
  'msi',
  'dmg',
  'pkg',
  'ipa',
  'zip',
  'rar',
  '7z',
  'tar',
  'gz',
  'jar',
  'so',
  'dll',
  'dylib',
  'bin',
  'class',
  'o',
  'a',
  'pdf',
  'doc',
  'docx',
  'xls',
  'xlsx',
  'ppt',
  'pptx',
  'png',
  'jpg',
  'jpeg',
  'gif',
  'webp',
  'ico',
  'mp3',
  'mp4',
  'mov',
  'wav',
  'woff',
  'woff2',
  'ttf',
  'otf',
};

bool isBinaryPath(String path) {
  final e = path.contains('.') ? path.split('.').last.toLowerCase() : '';
  return _kBinaryExt.contains(e);
}

String _humanSize(int bytes) {
  if (bytes >= 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  return '$bytes B';
}

class _OpenedTab {
  _OpenedTab(this.path);
  final String path;
  String? content;
  String? error;
  bool loading = false;
  int? sizeBytes;
  List<String>? _lines;

  /// Baris-baris file (lazy + normalisasi CRLF, buang trailing kosong).
  List<String> lines() {
    final cached = _lines;
    if (cached != null) return cached;
    var l = (content ?? '').replaceAll('\r', '').split('\n');
    if (l.length > 1 && l.last.isEmpty) l.removeLast();
    return _lines = l;
  }
}

/// Satu hasil pencarian di dalam file (baris + rentang kolom).
class _Match {
  _Match(this.line, this.start, this.end);
  final int line;
  final int start;
  final int end;
}

// Palet editor (VS Code Dark+)
const _kEditorBg = Color(0xFF1E1E1E);
const _kHeaderBg = Color(0xFF252526);
const _kDefault = Color(0xFFD4D4D4);
const _kGutter = Color(0xFF6E7681);
const _kGutterActive = Color(0xFFDCDCAA);
const _kMatchBg = Color(0xFF623315); // hasil cari lain (coklat VS Code)
const _kMatchCurBg = Color(0xFF9E6A03); // hasil cari aktif (oranye)
const _kCurLineBg = Color(0x12FFD54F);

class FileViewerPage extends StatefulWidget {
  const FileViewerPage({super.key, required this.path});

  final String path;

  /// Hook pengambilan konten via agent (di-set dari main.dart).
  static Future<String?> Function(String path)? agentFetch;

  /// Buka viewer + aktifkan tab untuk path ini (tab dipakai ulang).
  static void open(BuildContext context, String path) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => FileViewerPage(path: path)),
    );
  }

  @override
  State<FileViewerPage> createState() => _FileViewerPageState();
}

class _FileViewerPageState extends State<FileViewerPage> {
  static final List<_OpenedTab> _tabs = [];

  int _active = 0;

  // Pencarian dalam file
  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  final _itemScroll = ItemScrollController();
  bool _searchOpen = false;
  String _query = '';
  List<_Match> _matches = [];
  int _currentMatch = -1;

  _OpenedTab? get _current =>
      _tabs.isEmpty || _active < 0 || _active >= _tabs.length
      ? null
      : _tabs[_active];

  int? get _currentLine {
    if (_currentMatch < 0 || _currentMatch >= _matches.length) return null;
    return _matches[_currentMatch].line;
  }

  @override
  void initState() {
    super.initState();
    final idx = _tabs.indexWhere((t) => t.path == widget.path);
    if (idx >= 0) {
      _active = idx;
    } else {
      _tabs.add(_OpenedTab(widget.path));
      if (_tabs.length > 8) _tabs.removeAt(0); // maks 8 tab
      _active = _tabs.length - 1;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) => _load(_active));
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _load(int idx) async {
    if (idx < 0 || idx >= _tabs.length) return;
    final tab = _tabs[idx];
    if (tab.content != null || tab.loading) return;
    tab.loading = true;
    if (mounted) setState(() {});
    try {
      final isDesktop =
          Platform.isWindows || Platform.isMacOS || Platform.isLinux;
      if (isDesktop) {
        final f = File(tab.path);
        if (isBinaryPath(tab.path)) {
          // Binary: cek ada + ambil ukuran saja (isi tidak dibaca jadi teks).
          if (await f.exists()) {
            tab.sizeBytes = await f.length();
            tab.content = ''; // tandai sudah selesai load
          } else {
            tab.error = 'File tidak ditemukan di mesin ini.';
          }
        } else {
          tab.content = await f.exists() ? await f.readAsString() : null;
          tab.error ??= tab.content == null
              ? 'File tidak ditemukan di mesin ini.'
              : null;
        }
      } else if (isBinaryPath(tab.path)) {
        // Binary di VM: tidak ada isi teks untuk ditampilkan.
        tab.content = '';
        tab.error = null;
      } else {
        final fetch = FileViewerPage.agentFetch;
        if (fetch == null) {
          tab.error = 'Buka dari halaman chat untuk membaca file via agent.';
        } else {
          final raw = await fetch(tab.path);
          if (raw != null && raw.trim().startsWith('NOT_FOUND')) {
            tab.error = 'File tidak ada di VM.';
          } else if (raw == null) {
            tab.error = 'Gagal membaca via agent (masih ada proses berjalan?).';
          } else {
            final fence = RegExp(
              r'```[a-zA-Z0-9]*\s*\n([\s\S]*?)```',
            ).firstMatch(raw);
            tab.content = fence?.group(1) ?? raw;
          }
        }
      }
    } catch (e) {
      tab.error = '$e';
    } finally {
      tab.loading = false;
      if (mounted) setState(() {});
    }
  }

  void _closeTab(int idx) {
    setState(() {
      _tabs.removeAt(idx);
      if (_tabs.isEmpty) {
        Navigator.pop(context);
        return;
      }
      if (_active >= _tabs.length) _active = _tabs.length - 1;
      _recomputeMatches();
    });
  }

  // ------------------------------------------------------------------
  // Search dalam file
  // ------------------------------------------------------------------

  void _openSearch() {
    setState(() => _searchOpen = true);
    WidgetsBinding.instance.addPostFrameCallback(
      (_) => _searchFocus.requestFocus(),
    );
  }

  void _closeSearch() {
    _searchFocus.unfocus();
    setState(() {
      _searchOpen = false;
      _searchCtrl.clear();
      _query = '';
      _matches = [];
      _currentMatch = -1;
    });
  }

  void _onQuery(String q) {
    setState(() => _query = q);
    _recomputeMatches();
    if (mounted) setState(() {});
  }

  void _recomputeMatches() {
    _matches = [];
    _currentMatch = -1;
    final tab = _current;
    final q = _query.trim().toLowerCase();
    if (tab == null || tab.content == null || q.isEmpty) return;
    final lines = tab.lines();
    for (var li = 0; li < lines.length; li++) {
      final lower = lines[li].toLowerCase();
      var i = 0;
      while (true) {
        final idx = lower.indexOf(q, i);
        if (idx < 0) break;
        _matches.add(_Match(li, idx, idx + q.length));
        i = idx + q.length;
      }
    }
    if (_matches.isNotEmpty) {
      _currentMatch = 0;
      _jumpToCurrent(animate: false);
    }
  }

  void _jumpToCurrent({bool animate = true}) {
    if (_currentMatch < 0 || _currentMatch >= _matches.length) return;
    if (!_itemScroll.isAttached) return;
    _itemScroll.scrollTo(
      index: _matches[_currentMatch].line,
      alignment: 0.3,
      duration: Duration(milliseconds: animate ? 180 : 1),
    );
  }

  void _moveMatch(int delta) {
    if (_matches.isEmpty) return;
    setState(() {
      _currentMatch = (_currentMatch + delta) % _matches.length;
    });
    _jumpToCurrent();
  }

  /// Span satu baris: highlight VS Code + overlay hasil pencarian.
  List<TextSpan> _lineSpans(int lineIdx, String text) {
    final base = VscCodeBlock.highlightSpans(text);
    final q = _query.trim().toLowerCase();
    if (!_searchOpen || q.isEmpty || _matches.isEmpty) return base;

    final out = <TextSpan>[];
    var pos = 0;
    for (final s in base) {
      final sText = s.text ?? '';
      if (sText.isEmpty) {
        out.add(s);
        continue;
      }
      final low = sText.toLowerCase();
      var i = 0;
      while (i < sText.length) {
        final idx = low.indexOf(q, i);
        if (idx < 0) {
          out.add(TextSpan(text: sText.substring(i), style: s.style));
          break;
        }
        if (idx > i) {
          out.add(TextSpan(text: sText.substring(i, idx), style: s.style));
        }
        final abs = pos + idx;
        final isCur =
            _currentMatch >= 0 &&
            _currentMatch < _matches.length &&
            _matches[_currentMatch].line == lineIdx &&
            abs >= _matches[_currentMatch].start &&
            abs < _matches[_currentMatch].end;
        out.add(
          TextSpan(
            text: sText.substring(idx, idx + q.length),
            style: (s.style ?? const TextStyle()).copyWith(
              backgroundColor: isCur ? _kMatchCurBg : _kMatchBg,
            ),
          ),
        );
        i = idx + q.length;
      }
      pos += sText.length;
    }
    return out;
  }

  // ------------------------------------------------------------------
  // UI
  // ------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tab = _current;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          tab?.path ?? 'File',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          if (tab?.content != null)
            IconButton(
              tooltip: 'Cari di file (Ctrl+F)',
              icon: const Icon(Icons.search_rounded, size: 20),
              onPressed: _openSearch,
            ),
          if (tab?.content != null)
            IconButton(
              tooltip: 'Salin isi file',
              icon: const Icon(Icons.copy_rounded, size: 20),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: tab!.content!));
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Isi file dicopy')),
                );
              },
            ),
        ],
      ),
      body: CallbackShortcuts(
        bindings: {
          const SingleActivator(LogicalKeyboardKey.keyF, control: true):
              _openSearch,
          const SingleActivator(LogicalKeyboardKey.keyF, meta: true):
              _openSearch,
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (_searchOpen) _closeSearch();
          },
        },
        child: Focus(
          autofocus: true,
          child: Column(
            children: [
              SizedBox(
                height: 42,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 6,
                  ),
                  children: [
                    for (var i = 0; i < _tabs.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () {
                            setState(() {
                              _active = i;
                              _recomputeMatches();
                            });
                            _load(i);
                          },
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10),
                            decoration: BoxDecoration(
                              color: i == _active
                                  ? theme.colorScheme.primary.withOpacity(0.15)
                                  : theme.colorScheme.surfaceContainerHighest
                                        .withOpacity(0.4),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: i == _active
                                    ? theme.colorScheme.primary
                                    : theme.dividerColor,
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.description_outlined,
                                  size: 14,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(width: 5),
                                Text(
                                  _tabs[i].path
                                      .split(Platform.isWindows ? r'\' : '/')
                                      .last,
                                  style: const TextStyle(fontSize: 12.5),
                                ),
                                const SizedBox(width: 6),
                                InkWell(
                                  onTap: () => _closeTab(i),
                                  child: Icon(
                                    Icons.close_rounded,
                                    size: 14,
                                    color: theme.colorScheme.onSurfaceVariant,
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
              if (_searchOpen) ...[
                const Divider(height: 1),
                _buildSearchBar(theme),
              ],
              const Divider(height: 1),
              Expanded(child: _buildMain(theme, tab)),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSearchBar(ThemeData theme) {
    final total = _matches.length;
    final cur = total == 0 ? 0 : _currentMatch + 1;
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 4, 6),
      color: _kHeaderBg,
      child: Row(
        children: [
          Expanded(
            child: TextField(
              controller: _searchCtrl,
              focusNode: _searchFocus,
              style: const TextStyle(fontSize: 13.5),
              decoration: InputDecoration(
                isDense: true,
                hintText: 'Cari di file...',
                prefixIcon: const Icon(Icons.search_rounded, size: 18),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                filled: true,
                fillColor: theme.colorScheme.surfaceContainerHighest
                    .withOpacity(0.5),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: _onQuery,
              onSubmitted: (_) => _moveMatch(1), // Enter = hasil berikutnya
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              _query.isEmpty ? '' : '$cur/$total',
              style: theme.textTheme.labelSmall?.copyWith(
                fontFamily: monoFontFamily(),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Hasil sebelumnya',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.keyboard_arrow_up_rounded, size: 20),
            onPressed: total == 0 ? null : () => _moveMatch(-1),
          ),
          IconButton(
            tooltip: 'Hasil berikutnya',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.keyboard_arrow_down_rounded, size: 20),
            onPressed: total == 0 ? null : () => _moveMatch(1),
          ),
          IconButton(
            tooltip: 'Tutup pencarian',
            visualDensity: VisualDensity.compact,
            icon: const Icon(Icons.close_rounded, size: 18),
            onPressed: _closeSearch,
          ),
        ],
      ),
    );
  }

  Widget _buildMain(ThemeData theme, _OpenedTab? tab) {
    if (tab == null) return const SizedBox.shrink();
    if (tab.loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (tab.error != null && tab.content == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.error_outline_rounded,
                size: 32,
                color: theme.colorScheme.error,
              ),
              const SizedBox(height: 10),
              Text(
                tab.error!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () {
                  tab.error = null;
                  _load(_active);
                },
                icon: const Icon(Icons.refresh, size: 18),
                label: const Text('Coba lagi'),
              ),
            ],
          ),
        ),
      );
    }
    if (isBinaryPath(tab.path)) {
      return _buildBinaryCard(theme, tab);
    }
    return _buildEditor(tab);
  }

  /// Kartu untuk file binary (APK/EXE/DMG/ZIP/PDF/gambar): tidak ada isi teks
  /// yang bisa ditampilkan, jadi tampilkan info + tombol buka/simpan.
  Widget _buildBinaryCard(ThemeData theme, _OpenedTab tab) {
    final name = tab.path.split(Platform.isWindows ? r'\' : '/').last;
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    final sizeTxt = tab.sizeBytes != null ? _humanSize(tab.sizeBytes!) : '';
    final canOpenLocal =
        Platform.isWindows || Platform.isMacOS || Platform.isLinux;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.insert_drive_file_rounded,
              size: 56,
              color: theme.colorScheme.primary,
            ),
            const SizedBox(height: 14),
            Text(
              name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              [
                if (ext.isNotEmpty) ext.toUpperCase(),
                if (sizeTxt.isNotEmpty) sizeTxt,
                'binary - tidak bisa ditampilkan sebagai teks',
              ].join(' Â· '),
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                if (canOpenLocal)
                  FilledButton.icon(
                    onPressed: () => _openBinaryLocal(tab.path),
                    icon: const Icon(Icons.open_in_new_rounded, size: 18),
                    label: const Text('Buka file'),
                  )
                else
                  FilledButton.icon(
                    onPressed: () => _shareBinaryMobile(tab.path),
                    icon: const Icon(Icons.download_rounded, size: 18),
                    label: const Text('Simpan / Buka'),
                  ),
              ],
            ),
            if (canOpenLocal) ...[
              const SizedBox(height: 6),
              Text(
                'App ini jalan di mesin yang sama dengan file, '
                'jadi bisa dibuka langsung dari desktop.',
                textAlign: TextAlign.center,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Future<void> _openBinaryLocal(String path) async {
    try {
      if (Platform.isMacOS) {
        await Process.run('open', [path]);
      } else if (Platform.isLinux) {
        await Process.run('xdg-open', [path]);
      } else {
        await Process.run('cmd', ['/c', 'start', '', path]);
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Membuka ${path.split(r'\').last}...')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Gagal buka file: $e')));
      }
    }
  }

  Future<void> _shareBinaryMobile(String path) async {
    try {
      await SharePlus.instance.share(
        ShareParams(files: [XFile(path)], text: path.split(r'\').last),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Gagal bagikan file: $e')));
      }
    }
  }

  /// Editor ala VS Code: latar #1E1E1E, gutter nomor baris, lazy per baris.
  Widget _buildEditor(_OpenedTab tab) {
    return ColoredBox(
      color: _kEditorBg,
      child: ScrollablePositionedList.builder(
        itemCount: tab.lines().length,
        itemScrollController: _itemScroll,
        padding: const EdgeInsets.fromLTRB(0, 6, 0, 32),
        itemBuilder: (context, i) => _buildLine(tab, i),
      ),
    );
  }

  Widget _buildLine(_OpenedTab tab, int lineIdx) {
    final lines = tab.lines();
    final raw = lineIdx < lines.length ? lines[lineIdx] : '';
    final text = raw.isEmpty ? ' ' : raw; // jaga tinggi baris kosong
    final curLine = _currentLine;
    final isCur = curLine == lineIdx;
    return Container(
      color: isCur ? _kCurLineBg : null,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 46,
            child: Text(
              '${lineIdx + 1}',
              textAlign: TextAlign.right,
              style: TextStyle(
                fontFamily: monoFontFamily(),
                fontSize: 13,
                height: 1.5,
                color: _kGutter,
              ).copyWith(color: isCur ? _kGutterActive : _kGutter),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: SelectableText.rich(
              TextSpan(
                style: TextStyle(
                  fontFamily: monoFontFamily(),
                  fontSize: 13,
                  height: 1.5,
                  color: _kDefault,
                ),
                children: _lineSpans(lineIdx, text),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
