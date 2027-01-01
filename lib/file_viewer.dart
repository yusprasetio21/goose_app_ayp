/// Viewer file ala VS Code: tab-bar (bisa tutup per tab), syntax highlight
/// via VscCodeBlock, dan sumber konten adaptif:
/// - Windows/desktop: baca file langsung (app jalan di VM yang sama).
/// - Mobile: ambil via agent goose (onFetch -> prompt baca file di VM).
///
/// Path file yang disebut AI di chat otomatis di-linkify (lihat
/// [linkifyFilePaths]) dan diklik -> openSmartLink -> [FileViewerPage.open].
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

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

class _OpenedTab {
  _OpenedTab(this.path);
  final String path;
  String? content;
  String? error;
  bool loading = false;
}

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

  _OpenedTab? get _current =>
      _tabs.isEmpty || _active < 0 || _active >= _tabs.length
      ? null
      : _tabs[_active];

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

  Future<void> _load(int idx) async {
    if (idx < 0 || idx >= _tabs.length) return;
    final tab = _tabs[idx];
    if (tab.content != null || tab.loading) return;
    tab.loading = true;
    if (mounted) setState(() {});
    try {
      if (Platform.isWindows) {
        final f = File(tab.path);
        tab.content = await f.exists() ? await f.readAsString() : null;
        tab.error ??= tab.content == null
            ? 'File tidak ditemukan di mesin ini.'
            : null;
      } else {
        final fetch = FileViewerPage.agentFetch;
        if (fetch == null) {
          tab.error = 'Buka dari halaman chat untuk membaca file via agent.';
        } else {
          final raw = await fetch(
            'Baca file ini di VM dan balas HANYA isi file utuh dalam SATU '
            'blok kode ``` tanpa penjelasan dan tanpa memotong isi:\n'
            '${tab.path}\n'
            'Kalau file tidak ada, balas persis: NOT_FOUND',
          );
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
    });
  }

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
      body: Column(
        children: [
          SizedBox(
            height: 42,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              children: [
                for (var i = 0; i < _tabs.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () {
                        setState(() => _active = i);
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
          const Divider(height: 1),
          Expanded(child: _buildBody(theme, tab)),
        ],
      ),
    );
  }

  Widget _buildBody(ThemeData theme, _OpenedTab? tab) {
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
    final content = tab.content ?? '';
    return SingleChildScrollView(
      padding: const EdgeInsets.all(12),
      child: SizedBox(
        width: double.infinity,
        child: VscCodeBlock(code: content, language: _langOf(tab.path)),
      ),
    );
  }
}
