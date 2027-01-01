import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, LogicalKeyboardKey;
import 'package:flutter/widgets.dart' show SingleActivator;
import 'package:markdown_widget/markdown_widget.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'code_highlight.dart';
import 'content_viewer.dart';
import 'file_viewer.dart';
import 'ppt_deck.dart';

/// Merender teks assistant sebagai markdown (bold, list, code block, dll).
/// Blok ```mermaid otomatis jadi kartu "Grafik Alur" yang bisa diketuk
/// untuk membuka viewer diagram full-screen (mermaid.js via WebView).
class MarkdownWithDiagrams extends StatelessWidget {
  const MarkdownWithDiagrams({super.key, required this.text});

  final String text;

  static final _mermaidRe = RegExp(
    r'```mermaid\s*\n([\s\S]*?)```',
    caseSensitive: false,
  );

  static final _htmlRe = RegExp(
    r'```html\s*\n([\s\S]*?)```',
    caseSensitive: false,
  );

  static final _openMermaidRe = RegExp(
    r'```mermaid\s*\n([\s\S]*)$',
    caseSensitive: false,
  );

  static final _openHtmlRe = RegExp(
    r'```html\s*\n([\s\S]*)$',
    caseSensitive: false,
  );

  @override
  Widget build(BuildContext context) {
    final spans = <Widget>[];
    final matches = <_SpecialBlock>[];
    for (final m in _mermaidRe.allMatches(text)) {
      matches.add(
        _SpecialBlock(m.start, m.end, m.group(1) ?? '', _BlockKind.mermaid),
      );
    }
    for (final m in _htmlRe.allMatches(text)) {
      matches.add(
        _SpecialBlock(m.start, m.end, m.group(1) ?? '', _BlockKind.html),
      );
    }
    matches.sort((a, b) => a.start.compareTo(b.start));

    var last = 0;
    for (final m in matches) {
      if (m.start < last) continue; // overlap safety
      if (m.start > last) {
        spans.add(_md(context, text.substring(last, m.start)));
      }
      final code = m.code.trim();
      if (code.isNotEmpty) {
        spans.add(const SizedBox(height: 8));
        if (m.kind == _BlockKind.mermaid) {
          spans.add(_DiagramCard(code: code));
        } else if (PptDeckParser.looksLikeDeck(code)) {
          spans.add(PptDeckCard(code: code));
        } else {
          spans.add(_HtmlPreviewCard(code: code));
        }
        spans.add(const SizedBox(height: 8));
      }
      last = m.end;
    }

    if (last < text.length) {
      final tail = text.substring(last);
      final openMermaid = _openMermaidRe.firstMatch(tail);
      final openHtml = _openHtmlRe.firstMatch(tail);
      final open =
          (openMermaid != null &&
              (openHtml == null || openMermaid.start <= openHtml.start))
          ? openMermaid
          : openHtml;
      final isMermaid = open == openMermaid && openMermaid != null;
      if (open != null) {
        final before = tail.substring(0, open.start);
        if (before.trim().isNotEmpty) {
          spans.add(_md(context, before));
        }
        final partial = (open.group(1) ?? '').trim();
        spans.add(const SizedBox(height: 8));
        if (isMermaid) {
          spans.add(_DiagramCard(code: partial, isStreaming: true));
        } else if (PptDeckParser.looksLikeDeck(partial)) {
          spans.add(PptDeckCard(code: partial, isStreaming: true));
        } else {
          spans.add(_HtmlPreviewCard(code: partial, isStreaming: true));
        }
        spans.add(const SizedBox(height: 8));
      } else {
        spans.add(_md(context, tail));
      }
    }
    if (spans.isEmpty) spans.add(_md(context, text));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: spans,
    );
  }

  Widget _md(BuildContext context, String data) {
    // Path file yang disebut AI otomatis jadi link file:// -> viewer ala VS Code.
    data = linkifyFilePaths(data);
    final trimmed = data.trim();
    if (trimmed.isEmpty) return const SizedBox.shrink();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final base = isDark
        ? MarkdownConfig.darkConfig
        : MarkdownConfig.defaultConfig;
    final config = base.copy(
      configs: [
        LinkConfig(
          style: TextStyle(
            color: Theme.of(context).colorScheme.primary,
            decoration: TextDecoration.underline,
          ),
          onTap: (url) => openSmartLink(context, url),
        ),
        PConfig(
          textStyle:
              (isDark
                      ? PConfig.darkConfig.textStyle
                      : const PConfig().textStyle)
                  .copyWith(fontSize: 15.5, height: 1.6),
        ),
        CodeConfig(
          style:
              (isDark ? CodeConfig.darkConfig.style : const CodeConfig().style)
                  .copyWith(fontSize: 13, height: 1.5),
        ),
        // Tabel: bisa digeser horizontal saat melebihi lebar layar (potret).
        TableConfig(
          wrapper: (table) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: table,
          ),
          headerStyle: const TextStyle(
            fontSize: 13,
            height: 1.45,
            fontWeight: FontWeight.w600,
          ),
          bodyStyle: const TextStyle(fontSize: 13, height: 1.45),
        ),
        // Blok kode ber-fence: syntax highlight ala VS Code (Dark+).
        PreConfig(
          textStyle: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 13,
            height: 1.5,
          ),
          wrapper: (child, code, language) {
            final lang = (language ?? '').toLowerCase();
            const deckLangs = {'ppt', 'pptx', 'slides', 'deck', 'html-slides'};
            if (deckLangs.contains(lang)) {
              return PptDeckCard(code: code);
            }
            return VscCodeBlock(code: code, language: language);
          },
        ),
      ],
    );
    return MarkdownBlock(data: trimmed, config: config);
  }
}

enum _BlockKind { mermaid, html }

class _SpecialBlock {
  _SpecialBlock(this.start, this.end, this.code, this.kind);
  final int start;
  final int end;
  final String code;
  final _BlockKind kind;
}

/// WebView (webview_flutter) hanya tersedia di Android/iOS. Di desktop
/// tampilkan fallback supaya tidak crash saat mermaid/HTML dirender.
bool _webViewSupported() {
  if (kIsWeb) return false;
  return Platform.isAndroid || Platform.isIOS;
}

/// Pembungkus halaman desktop: punya tombol Back yang selalu tersedia,
/// judul, dan area isi yang bisa di-scroll (supaya konten panjang tidak
/// membuat route macet).
class _DesktopFallbackScaffold extends StatelessWidget {
  const _DesktopFallbackScaffold({
    super.key,
    required this.title,
    required this.child,
    this.actions = const <Widget>[],
    this.backgroundColor,
  });

  final String title;
  final Widget child;
  final List<Widget> actions;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      backgroundColor: backgroundColor,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Kembali',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          },
        ),
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: actions,
      ),
      body: CallbackShortcuts(
        bindings: <ShortcutActivator, VoidCallback>{
          const SingleActivator(LogicalKeyboardKey.escape): () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          },
        },
        child: Focus(
          autofocus: true,
          child: SafeArea(
            child: Column(
              children: [
                Material(
                  color: theme.colorScheme.surfaceContainerHighest.withOpacity(
                    0.5,
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.desktop_windows_rounded,
                          size: 14,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Tampilan desktop: pratinjau visual aktif di aplikasi mobile. '
                            'Isi HTML ditampilkan di bawah (bisa di-copy).',
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
                    child: child,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

Widget _webviewFallback(BuildContext context, String kind, String code) {
  final theme = Theme.of(context);
  return Card(
    margin: const EdgeInsets.symmetric(vertical: 4),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.desktop_windows,
                size: 18,
                color: theme.colorScheme.onSurfaceVariant,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Preview $kind hanya tersedia di aplikasi mobile. '
                  'Isi bloknya ditampilkan di bawah.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          VscCodeBlock(
            code: code,
            language: kind == 'HTML' ? 'html' : 'mermaid',
          ),
        ],
      ),
    ),
  );
}

class _HtmlPreviewCard extends StatelessWidget {
  const _HtmlPreviewCard({required this.code, this.isStreaming = false});
  final String code;
  final bool isStreaming;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canOpen = code.trim().isNotEmpty && !isStreaming;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: canOpen
          ? () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => HtmlPreviewPage(html: code)),
            )
          : null,
      child: Ink(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerHighest.withOpacity(0.7),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: theme.colorScheme.primary.withOpacity(0.28),
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.web_asset_outlined,
                size: 20,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isStreaming
                        ? 'Preview web sedang dibuat...'
                        : 'Preview Web / HTML',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isStreaming
                        ? 'Kode HTML sedang streaming, preview siap saat selesai'
                        : 'Ketuk untuk lihat hasil desain (mobile/desktop)',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (isStreaming)
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: theme.colorScheme.primary,
                ),
              )
            else
              Icon(
                Icons.arrow_outward_rounded,
                size: 18,
                color: theme.colorScheme.primary,
              ),
          ],
        ),
      ),
    );
  }
}

class HtmlPreviewPage extends StatefulWidget {
  const HtmlPreviewPage({super.key, required this.html});
  final String html;

  @override
  State<HtmlPreviewPage> createState() => _HtmlPreviewPageState();
}

class _HtmlPreviewPageState extends State<HtmlPreviewPage> {
  WebViewController? _controller;
  bool _desktopMode = false;
  bool _loading = true;

  static const _desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

  bool get _useWebView => _webViewSupported();

  @override
  void initState() {
    super.initState();
    if (_useWebView) {
      _controller = _createController();
      _load();
    }
  }

  WebViewController _createController() {
    return WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFFFFFFFF))
      ..setUserAgent(_desktopMode ? _desktopUa : null)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
          },
        ),
      );
  }

  void _load() {
    _controller?.loadHtmlString(_prepareHtml(widget.html));
  }

  void _toggleMode() {
    setState(() {
      _desktopMode = !_desktopMode;
      _loading = true;
    });
    // Satu controller dipertahankan: cukup ganti User-Agent + muat ulang.
    // (Mengganti instance controller bikin platform view tidak re-attach
    // dengan benar -> toggle terasa mati.)
    _controller?.setUserAgent(_desktopMode ? _desktopUa : null);
    _load();
  }

  /// Mode desktop: override viewport meta ke lebar 1280 supaya halaman
  /// merender tata letak desktop lalu di-zoom-out memenuhi layar -
  /// persis perilaku tombol "Desktop site" di Chrome mobile.
  String _prepareHtml(String html) {
    if (!_desktopMode) return html;
    final re = RegExp(r'<meta[^>]*viewport[^>]*>', caseSensitive: false);
    if (re.hasMatch(html)) {
      return html.replaceAllMapped(
        re,
        (_) => '<meta name="viewport" content="width=1280">',
      );
    }
    return html.replaceFirst(
      RegExp(r'(<head[^>]*>)', caseSensitive: false),
      r'$1<meta name="viewport" content="width=1280">',
    );
  }

  @override
  Widget build(BuildContext context) {
    // DESKTOP: webview_flutter tidak punya implementasi untuk
    // Windows/macOS/Linux. Jangan pernah membuat WebViewWidget di sini —
    // sebelumnya itu bikin route menggantung tanpa tombol kembali.
    if (!_useWebView) {
      return _DesktopFallbackScaffold(
        title: 'Preview HTML',
        actions: [
          IconButton(
            tooltip: 'Copy HTML',
            icon: const Icon(Icons.copy_rounded),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: widget.html));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('HTML disalin ke clipboard')),
              );
            },
          ),
        ],
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Kode HTML presentasi / desain',
              style: Theme.of(
                context,
              ).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            VscCodeBlock(code: widget.html, language: 'html'),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Kembali',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          },
        ),
        title: const Text('Preview HTML'),
        actions: [
          IconButton(
            tooltip: _desktopMode ? 'Mode mobile' : 'Mode desktop',
            icon: Icon(
              _desktopMode
                  ? Icons.phone_iphone_rounded
                  : Icons.desktop_windows_rounded,
            ),
            onPressed: _toggleMode,
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              setState(() => _loading = true);
              _load();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Material(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              child: Row(
                children: [
                  const Icon(Icons.web_asset_outlined, size: 14),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Preview desain web (${_desktopMode ? "Desktop" : "Mobile"})',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_loading) const LinearProgressIndicator(minHeight: 2),
          Expanded(
            child: Align(
              alignment: Alignment.topCenter,
              child: _desktopMode
                  ? SizedBox.expand(
                      child: WebViewWidget(controller: _controller!),
                    )
                  : Container(
                      margin: const EdgeInsets.symmetric(vertical: 10),
                      constraints: const BoxConstraints(maxWidth: 420),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: WebViewWidget(controller: _controller!),
                    ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DiagramCard extends StatelessWidget {
  const _DiagramCard({required this.code, this.isStreaming = false});

  final String code;
  final bool isStreaming;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canOpen = code.trim().isNotEmpty && !isStreaming;
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: canOpen
          ? () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => MermaidViewerPage(code: code)),
            )
          : null,
      child: Ink(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [
              theme.colorScheme.primaryContainer.withOpacity(0.45),
              theme.colorScheme.surfaceContainerHighest.withOpacity(0.9),
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(
            color: theme.colorScheme.primary.withOpacity(0.35),
            width: 1,
          ),
        ),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: theme.colorScheme.primary.withOpacity(0.12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(
                Icons.hub_outlined,
                size: 20,
                color: theme.colorScheme.primary,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isStreaming
                        ? 'Grafik alur sedang dibuat...'
                        : 'Grafik Alur',
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isStreaming
                        ? 'Diagram akan tampil otomatis saat selesai'
                        : 'Ketuk untuk buka tampilan diagram interaktif',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (isStreaming)
              SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: theme.colorScheme.primary,
                ),
              )
            else
              Icon(
                Icons.arrow_outward_rounded,
                size: 18,
                color: theme.colorScheme.primary,
              ),
          ],
        ),
      ),
    );
  }
}

class MermaidViewerPage extends StatefulWidget {
  const MermaidViewerPage({super.key, required this.code});

  final String code;

  @override
  State<MermaidViewerPage> createState() => _MermaidViewerPageState();
}

class _MermaidViewerPageState extends State<MermaidViewerPage> {
  WebViewController? _controller;
  bool _loading = true;

  bool get _useWebView => _webViewSupported();

  @override
  void initState() {
    super.initState();
    if (!_useWebView) {
      _loading = false;
      return;
    }
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF121418))
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
          },
        ),
      )
      ..loadHtmlString(_buildHtml(widget.code));
  }

  static String _buildHtml(String code) {
    // Escape agar aman dimasukkan ke dalam HTML.
    final safe = code
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;');
    return '''
<!DOCTYPE html>
<html>
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1, maximum-scale=5, user-scalable=yes">
<script src="https://cdn.jsdelivr.net/npm/mermaid@11/dist/mermaid.min.js"></script>
<style>
  :root { color-scheme: dark; }
  body {
    background:#121418;
    margin:0;
    padding:16px;
    font-family: -apple-system, BlinkMacSystemFont, "Segoe UI", Roboto, sans-serif;
    color:#e6e6e6;
  }
  .hint {
    font-size:12px;
    color:#9aa4af;
    margin-bottom:12px;
    text-align:center;
  }
  .wrap {
    overflow:auto;
    -webkit-overflow-scrolling:touch;
    padding-bottom:24px;
  }
  .mermaid {
    display:flex;
    justify-content:center;
    min-width: max-content;
  }
  .mermaid svg {
    max-width: 100%;
    height: auto;
  }
</style>
</head>
<body>
<div class="hint">Pinch / zoom untuk memperbesar diagram</div>
<div class="wrap"><div class="mermaid">$safe</div></div>
<script>
  mermaid.initialize({
    startOnLoad: true,
    theme: 'dark',
    securityLevel: 'loose',
    flowchart: { useMaxWidth: false, htmlLabels: true, curve: 'basis' }
  });
</script>
</body>
</html>
''';
  }

  @override
  Widget build(BuildContext context) {
    // DESKTOP: jangan pernah build WebViewWidget (tidak didukung di
    // Windows/macOS/Linux) -> tampilkan kode diagram + tombol kembali.
    if (!_useWebView) {
      return _DesktopFallbackScaffold(
        title: 'Grafik Alur',
        backgroundColor: const Color(0xFF121418),
        actions: [
          IconButton(
            tooltip: 'Copy kode',
            icon: const Icon(Icons.copy_rounded, color: Colors.white70),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: widget.code));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(content: Text('Kode diagram disalin')),
              );
            },
          ),
        ],
        child: VscCodeBlock(code: widget.code, language: 'mermaid'),
      );
    }

    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Kembali',
          icon: const Icon(Icons.arrow_back_rounded),
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            }
          },
        ),
        title: const Text('Grafik Alur'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () {
              setState(() => _loading = true);
              _controller?.loadHtmlString(_buildHtml(widget.code));
            },
          ),
        ],
      ),
      backgroundColor: const Color(0xFF121418),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller!),
          if (_loading)
            const Positioned(
              top: 0,
              left: 0,
              right: 0,
              child: LinearProgressIndicator(minHeight: 2),
            ),
        ],
      ),
    );
  }
}
