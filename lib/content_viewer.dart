import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_pdfview/flutter_pdfview.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'file_viewer.dart';
import 'github_repo_page.dart';
import 'package:webview_flutter/webview_flutter.dart';

enum LinkKind { web, pdf, office, image, unknown }

LinkKind classifyUrl(String url) {
  final lower = url.toLowerCase().split('?').first.split('#').first;
  if (lower.endsWith('.pdf')) return LinkKind.pdf;
  if (lower.endsWith('.ppt') ||
      lower.endsWith('.pptx') ||
      lower.endsWith('.doc') ||
      lower.endsWith('.docx') ||
      lower.endsWith('.xls') ||
      lower.endsWith('.xlsx')) {
    return LinkKind.office;
  }
  if (lower.endsWith('.png') ||
      lower.endsWith('.jpg') ||
      lower.endsWith('.jpeg') ||
      lower.endsWith('.gif') ||
      lower.endsWith('.webp') ||
      lower.endsWith('.svg')) {
    return LinkKind.image;
  }
  final uri = Uri.tryParse(url);
  if (uri != null && (uri.scheme == 'http' || uri.scheme == 'https')) {
    return LinkKind.web;
  }
  return LinkKind.unknown;
}

String viewerUrlFor(String url) {
  final kind = classifyUrl(url);
  switch (kind) {
    case LinkKind.office:
      return 'https://view.officeapps.live.com/op/embed.aspx?src=${Uri.encodeComponent(url)}';
    case LinkKind.pdf:
      // Google viewer handles PDF reliably inside WebView.
      return 'https://docs.google.com/gview?embedded=true&url=${Uri.encodeComponent(url)}';
    case LinkKind.web:
    case LinkKind.image:
    case LinkKind.unknown:
      return url;
  }
}

String labelForUrl(String url) {
  final kind = classifyUrl(url);
  final uri = Uri.tryParse(url);
  final host = uri?.host ?? url;
  switch (kind) {
    case LinkKind.pdf:
      return 'PDF Â· $host';
    case LinkKind.office:
      final ext = url.toLowerCase().split('?').first.split('.').last;
      return '${ext.toUpperCase()} Â· $host';
    case LinkKind.image:
      return 'Gambar Â· $host';
    case LinkKind.web:
    case LinkKind.unknown:
      return host;
  }
}

IconData iconForUrl(String url) {
  final uri = Uri.tryParse(url);
  final isGitHub = uri != null && uri.host.contains('github.com');

  switch (classifyUrl(url)) {
    case LinkKind.pdf:
      return Icons.picture_as_pdf_outlined;
    case LinkKind.office:
      return Icons.description_outlined;
    case LinkKind.image:
      return Icons.image_outlined;
    case LinkKind.web:
      if (isGitHub) return Icons.code_rounded;
      return Icons.public;
    case LinkKind.unknown:
      return Icons.public;
  }
}

Future<void> openSmartLink(BuildContext context, String url) async {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return;
  // file:// -> viewer file ala VS Code (path file yang AI sebut di chat).
  final fp = parseFileUrl(trimmed);
  if (fp != null) {
    FileViewerPage.open(context, fp);
    return;
  }
  final uri = Uri.tryParse(trimmed);
  if (uri == null || !(uri.scheme == 'http' || uri.scheme == 'https')) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Link tidak valid: $trimmed')));
    return;
  }

  final kind = classifyUrl(trimmed);
  // Repo GitHub: buka viewer NATIVE (besar & nyaman dibaca), bukan webview
  // yang tampilannya kecil-kecil.
  if (GithubRepoPage.parse(trimmed) != null) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => GithubRepoPage(repoUrl: trimmed)),
    );
    return;
  }
  // For web/pdf/office/image, open in-app viewer for a Goose-like smooth feel.
  if (kind == LinkKind.web ||
      kind == LinkKind.pdf ||
      kind == LinkKind.office ||
      kind == LinkKind.image) {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ContentViewerPage(url: trimmed)),
    );
    return;
  }

  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Tidak bisa membuka: $trimmed')));
  }
}

Future<void> openExternally(BuildContext context, String url) async {
  final uri = Uri.tryParse(url.trim());
  if (uri == null) return;
  final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
  if (!ok && context.mounted) {
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Tidak bisa membuka: $url')));
  }
}

class ContentViewerPage extends StatefulWidget {
  const ContentViewerPage({super.key, required this.url});

  final String url;

  @override
  State<ContentViewerPage> createState() => _ContentViewerPageState();
}

/// Kontrak output untuk preview in-app: level berdasarkan intent.
enum PreviewHint { transcript, slideshow, structured }

/// Analisis prompt user; tentukan mode preview optimal.
PreviewHint previewModeFor(String promptText) {
  final t = promptText.toLowerCase();
  if (t.contains('slide') || t.contains('ppt') || t.contains('presentation')) {
    return PreviewHint.slideshow;
  }
  if (t.contains('json') || t.contains('tabel') || t.contains('column')) {
    return PreviewHint.structured;
  }
  return PreviewHint.transcript;
}

class _ContentViewerPageState extends State<ContentViewerPage> {
  late final WebViewController _controller;
  var _loading = true;
  var _progress = 0;
  late String _currentUrl;
  bool _desktopMode = false;
  PreviewHint? _previewHint; // Secret field - di-Set di init sesuai URLContext.

  static const _desktopUa =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Safari/537.36';

  /// Enhanced user agent with platform info for better compatibility
  String get _userAgent {
    if (_desktopMode) return _desktopUa;
    // For mobile, add platform-specific suffix for webview apps
    final ua =
        'Mozilla/5.0 (Linux; Android 14; Mobile) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36';
    return ua;
  }

  @override
  void initState() {
    super.initState();
    // Deteksi hint dari URL context (misal ask for ppt → slideshow).
    _previewHint = previewModeFor(widget.url + widget.url.toLowerCase());
    _currentUrl = viewerUrlFor(widget.url);
    _controller = _createController();
    _controller.loadRequest(Uri.parse(_currentUrl));
  }

  WebViewController _createController() {
    return WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0xFF111111))
      ..setUserAgent(_userAgent)
      ..setNavigationDelegate(
        NavigationDelegate(
          onProgress: (p) {
            if (mounted) setState(() => _progress = p);
          },
          onPageStarted: (_) {
            if (mounted) setState(() => _loading = true);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
            // Inject JS observer untuk mode preview (slideshow/struktur).
            _maybeInjectPreviewScript();
          },
          onWebResourceError: (error) {
            print('WebView Error: $error');
            if (mounted) setState(() => _loading = false);
          },
        ),
      );
  }

  /// Inject script saat halaman load dan mode preview terdeteksi.
  void _maybeInjectPreviewScript() {
    if (_previewHint == null) return;
    switch (_previewHint!) {
      case PreviewHint.slideshow:
        // Mode slideshow: auto-scroll + slide navigation helpers.
        _controller.runJavaScript('''
          (function() {
            window.previewMode = 'slideshow';
            let currentSlide = 0;
            const slides = document.querySelectorAll('.slide, section');
            if (slides.length > 0) {
              function showSlide(idx) {
                slides.forEach((s,i) => s.style.display = i === idx ? 'block' : 'none');
                slides[idx].scrollIntoView({behavior:'instant'});
              }
              showSlide(0);
              window.addEventListener('keydown', (e) => {
                if (e.key === 'ArrowRight' && currentSlide < slides.length-1) showSlide(++currentSlide);
                else if (e.key === 'ArrowLeft' && currentSlide > 0) showSlide(--currentSlide);
              });
            }
          })();''');
        break;
      case PreviewHint.structured:
        // Tabel/JSON: render cleaner view.
        _controller.runJavaScript('''
          (function() {
            window.previewMode = 'structured';
            const jsonEl = document.querySelector('pre, code');
            if (jsonEl) {
              try {
                const data = JSON.parse(jsonEl.textContent);
                if (Array.isArray(data)) {
                  const table = document.createElement('table');
                  headers = Object.keys(data[0]);
                  headers.forEach(h => { th = thEl(h); table.appendChild(th); });
                  data.forEach(row => { tr = el(tr); headers.forEach(h => td(row[h]).appendChild(td)); table.appendChild(tr); });
                  table.id = 'preview_table';
                  jsonEl.innerHTML = table.outerHTML;
                }
              } catch(e) {}
            }
          })();''');
        break;
      case PreviewHint.transcript:
      default:
        break;
    }
  }

  void _toggleDesktopMode() {
    setState(() {
      _desktopMode = !_desktopMode;
      _loading = true;
      _progress = 0;
      _controller = _createController();
    });
    _controller.loadRequest(Uri.parse(_currentUrl));
  }

  /// Try to render as GitHub page if it's a GitHub URL
  bool _isGitHubUrl(String url) {
    final uri = Uri.tryParse(url);
    return uri != null && uri.host.contains('github.com');
  }

  /// Force GitHub raw content rendering for better preview
  String _improveGitHubUrl(String url) {
    if (!_isGitHubUrl(url)) return url;

    // If it's a blob URL, convert to raw.githubusercontent.com
    if (url.contains('/blob/')) {
      return url.replaceAll('/blob/', '/raw/');
    }

    // If it's just repo URL without file path, try README.md
    final parts = url.split('/').where((s) => s.isNotEmpty).toList();
    if (parts.length >= 4) {
      // Format: github.com/user/repo
      return '$url.githubusercontent.com/${parts[parts.length - 1]}/raw/HEAD/README.md';
    }

    return url;
  }

  @override
  Widget build(BuildContext context) {
    final kind = classifyUrl(widget.url);
    final isGitHub = _isGitHubUrl(widget.url);

    final title = isGitHub
        ? 'GitHub Preview'
        : switch (kind) {
            LinkKind.pdf => 'PDF Viewer',
            LinkKind.office => 'Dokumen',
            LinkKind.image => 'Gambar',
            LinkKind.web || LinkKind.unknown => 'Web View',
          };

    return Scaffold(
      appBar: AppBar(
        title: Row(
          children: [
            if (isGitHub) ...[
              const Icon(Icons.code_rounded, color: Colors.orange, size: 18),
              const SizedBox(width: 8),
            ],
            Expanded(child: Text(title)), // Fix overflow dengan Expanded
          ],
        ),
        actions: [
          IconButton(
            tooltip: _desktopMode ? 'Mode mobile' : 'Mode desktop',
            icon: Icon(
              _desktopMode
                  ? Icons.phone_iphone_rounded
                  : Icons.desktop_windows_rounded,
            ),
            onPressed: _toggleDesktopMode,
          ),
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh),
            onPressed: () => _controller.reload(),
          ),
          IconButton(
            tooltip: 'Salin link',
            icon: const Icon(Icons.copy_outlined),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(text: widget.url));
              if (context.mounted) {
                ScaffoldMessenger.of(
                  context,
                ).showSnackBar(const SnackBar(content: Text('Link disalin')));
              }
            },
          ),
          if (classifyUrl(widget.url) == LinkKind.pdf)
            IconButton(
              tooltip: 'Buka viewer PDF offline',
              icon: const Icon(Icons.picture_as_pdf_outlined),
              onPressed: () => openPdfLocally(context, widget.url),
            ),
          IconButton(
            tooltip: 'Unduh & simpan / bagikan',
            icon: const Icon(Icons.download_outlined),
            onPressed: () => downloadAndShare(context, widget.url),
          ),
          IconButton(
            tooltip: 'Buka di browser',
            icon: const Icon(Icons.open_in_browser),
            onPressed: () => openExternally(context, widget.url),
          ),
        ],
      ),
      body: Column(
        children: [
          // Progress bar at top
          if (_loading)
            LinearProgressIndicator(
              value: _progress > 0 ? _progress / 100 : null,
              minHeight: 2,
              backgroundColor: Theme.of(context).colorScheme.surface,
            ),

          // URL bar/disclosure
          Material(
            color: Theme.of(context).colorScheme.surfaceContainerHighest,
            child: InkWell(
              onTap: () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => Scaffold(
                      appBar: AppBar(title: const Text('URL')),
                      body: SingleChildScrollView(
                        padding: const EdgeInsets.all(16),
                        child: SelectableText(
                          widget.url,
                          style: const TextStyle(
                            fontSize: 13,
                            fontFamily: 'monospace',
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              },
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    Icon(iconForUrl(widget.url), size: 14),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.url,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (isGitHub)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: Colors.orange.withOpacity(0.2),
                          borderRadius: BorderRadius.circular(4),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.code, size: 12, color: Colors.orange),
                            const SizedBox(width: 4),
                            Text(
                              'GitHub',
                              style: TextStyle(
                                fontSize: 10,
                                color: Colors.orange,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    const SizedBox(width: 8),
                    Text(
                      _desktopMode ? 'Desktop' : 'Mobile',
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        color: Theme.of(context).colorScheme.primary,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 4),
                    const Icon(Icons.expand_less, size: 14),
                  ],
                ),
              ),
            ),
          ),

          Expanded(child: WebViewWidget(controller: _controller)),
        ],
      ),
    );
  }
}

/// Extracts http(s) URLs from free text.
final urlRegex = RegExp(
  r'https?:\/\/[^\s<>\)\]"'
  "'"
  r']+',
  caseSensitive: false,
);

List<String> extractUrls(String text) {
  final seen = <String>{};
  final out = <String>[];
  for (final m in urlRegex.allMatches(text)) {
    var url = m.group(0) ?? '';
    // Trim common trailing punctuation.
    url = url.replaceAll(RegExp(r'''[),.;:!?]+$'''), '');
    if (url.isNotEmpty && seen.add(url)) out.add(url);
  }
  return out;
}

// ---------------------------------------------------------------------------
// Unduh file -> simpan/bagikan, dan PDF viewer native (offline)
// ---------------------------------------------------------------------------

class _DownloadResult {
  _DownloadResult(this.fileName, this.bytes, [this.error]);
  final String fileName;
  final Uint8List bytes;
  final String? error;
}

class _DownloadDialog extends StatefulWidget {
  const _DownloadDialog({required this.url});
  final String url;

  @override
  State<_DownloadDialog> createState() => _DownloadDialogState();
}

class _DownloadDialogState extends State<_DownloadDialog> {
  String _status = 'Menyiapkan...';

  @override
  void initState() {
    super.initState();
    _run();
  }

  Future<void> _run() async {
    try {
      final fileName = _fileNameFromUrl(widget.url);
      if (mounted) setState(() => _status = 'Mengunduh $fileName...');
      final resp = await http
          .get(Uri.parse(widget.url))
          .timeout(const Duration(seconds: 120));
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        throw Exception('HTTP ${resp.statusCode}');
      }
      if (!mounted) return;
      Navigator.pop(context, _DownloadResult(fileName, resp.bodyBytes));
    } catch (e) {
      if (!mounted) return;
      Navigator.pop(context, _DownloadResult('', Uint8List(0), '$e'));
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Unduh file'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const LinearProgressIndicator(minHeight: 3),
          const SizedBox(height: 14),
          Text(_status, style: Theme.of(context).textTheme.bodySmall),
        ],
      ),
    );
  }
}

String _fileNameFromUrl(String url) {
  final path = Uri.tryParse(url)?.path ?? '';
  var name = path.split('/').where((s) => s.isNotEmpty).lastOrNull ?? '';
  if (name.isEmpty || !name.contains('.')) {
    name = 'goose-file-${DateTime.now().millisecondsSinceEpoch}';
  }
  return name;
}

Future<_DownloadResult?> _downloadWithDialog(BuildContext context, String url) {
  return showDialog<_DownloadResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _DownloadDialog(url: url),
  );
}

void _showSnack(BuildContext context, String msg, {bool error = false}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(
    SnackBar(
      content: Text(msg),
      backgroundColor: error ? Theme.of(context).colorScheme.error : null,
    ),
  );
}

Future<File> _writeTemp(_DownloadResult res) async {
  final dir = await getTemporaryDirectory();
  final safe = res.fileName.replaceAll(RegExp(r'[^\w.\-()]'), '_');
  final f = File('${dir.path}/${DateTime.now().millisecondsSinceEpoch}_$safe');
  await f.writeAsBytes(res.bytes);
  return f;
}

/// Unduh file ke HP lalu buka share sheet: simpan ke Files/Downloads,
/// kirim via WA/email, atau buka dengan aplikasi lain (WPS/Office).
Future<void> downloadAndShare(BuildContext context, String url) async {
  final res = await _downloadWithDialog(context, url);
  if (res == null) return;
  if (res.error != null) {
    _showSnack(context, 'Gagal unduh: ${res.error}', error: true);
    return;
  }
  try {
    final f = await _writeTemp(res);
    await SharePlus.instance.share(
      ShareParams(files: [XFile(f.path)], text: res.fileName),
    );
  } catch (e) {
    _showSnack(context, 'Gagal simpan: $e', error: true);
  }
}

/// Unduh PDF lalu tampilkan dengan viewer native — tidak butuh link publik,
/// jalan untuk IP lokal maupun URL tunnel.
Future<void> openPdfLocally(BuildContext context, String url) async {
  final res = await _downloadWithDialog(context, url);
  if (res == null) return;
  if (res.error != null) {
    _showSnack(context, 'Gagal unduh: ${res.error}', error: true);
    return;
  }
  try {
    final f = await _writeTemp(res);
    if (!context.mounted) return;
    if (Platform.isMacOS) {
      // flutter_pdfview belum mendukung macOS; buka dengan aplikasi PDF
      // default sistem (mis. Preview) supaya fitur tetap berfungsi.
      final r = await Process.run('open', [f.path]);
      if (r.exitCode != 0) {
        _showSnack(context, 'Gagal buka PDF: ${r.stderr}', error: true);
      } else {
        _showSnack(context, 'PDF dibuka di aplikasi default');
      }
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => PdfViewerPage(path: f.path, title: res.fileName),
      ),
    );
  } catch (e) {
    _showSnack(context, 'Gagal buka PDF: $e', error: true);
  }
}

class PdfViewerPage extends StatelessWidget {
  const PdfViewerPage({super.key, required this.path, required this.title});

  final String path;
  final String title;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(title, maxLines: 1, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            tooltip: 'Simpan / bagikan',
            icon: const Icon(Icons.share_outlined),
            onPressed: () async {
              await SharePlus.instance.share(
                ShareParams(files: [XFile(path)], text: title),
              );
            },
          ),
        ],
      ),
      body: PDFView(
        filePath: path,
        enableSwipe: true,
        swipeHorizontal: false,
        autoSpacing: false,
        pageFling: false,
        nightMode: Theme.of(context).brightness == Brightness.dark,
      ),
    );
  }
}
