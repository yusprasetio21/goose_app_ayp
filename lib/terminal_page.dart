/// Terminal + SFTP ala MobaXterm (tab di sidebar desktop: "Terminal").
///
/// - Tab **Terminal**: shell interaktif di VM (cmd) via WS term-bridge.
///   Ketik perintah + Enter -> output tampil (monospace, scrollable).
/// - Tab **Files (SFTP)**: browse folder VM, upload (tombol/drag-drop),
///   download, buat folder, hapus. Klik file -> unduh & buka (share/opsi).
library;

import 'dart:async';
import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'term_bridge.dart';

/// Konfigurasi koneksi term-bridge (diisi dari settings / default_config).
class TermBridgeConfig {
  const TermBridgeConfig({required this.baseUrl, required this.token});
  final String baseUrl;
  final String token;

  bool get isConfigured => baseUrl.trim().isNotEmpty;
}

class TerminalPage extends StatefulWidget {
  const TerminalPage({
    super.key,
    required this.config,
    this.embedded = false,
    this.onExit,
  });

  final TermBridgeConfig config;
  final bool embedded;
  final VoidCallback? onExit;

  @override
  State<TerminalPage> createState() => _TerminalPageState();
}

class _TerminalPageState extends State<TerminalPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  TermBridge? _bridge;

  // --- terminal ---
  TermSession? _session;
  final _output = StringBuffer();
  final _inputCtrl = TextEditingController();
  final _outScroll = ScrollController();
  bool _connecting = false;
  bool _ready = false;
  String? _termError;

  // --- sftp ---
  String _cwd = '';
  TermDirListing? _listing;
  bool _loadingDir = false;
  String? _sftpError;
  bool _uploading = false;
  String _uploadMsg = '';
  bool _dragHover = false;

  @override
  void initState() {
    super.initState();
    if (widget.config.isConfigured) {
      _bridge = TermBridge(
        baseUrl: widget.config.baseUrl,
        token: widget.config.token,
      );
      _cwd = Platform.isWindows ? r'C:\Users\Admin' : '/';
      _init();
    }
  }

  Future<void> _init() async {
    final b = _bridge;
    if (b == null) return;
    final ok = await b.health();
    if (!mounted) return;
    if (!ok) {
      setState(() {
        _termError = 'term-bridge tidak terjangkau (${widget.config.baseUrl})';
        _sftpError = _termError;
      });
      return;
    }
    _openTerminal();
    _loadDir(_cwd);
  }

  void _openTerminal() {
    final b = _bridge;
    if (b == null) return;
    setState(() {
      _connecting = true;
      _termError = null;
      _output.clear();
    });
    try {
      _session = b.openTerminal(
        cwd: _cwd,
        onOutput: (data) {
          _output.write(data);
          if (mounted) setState(() {});
          WidgetsBinding.instance.addPostFrameCallback((_) => _scrollBottom());
        },
        onExit: (_) {
          if (mounted) setState(() => _ready = false);
        },
      );
      setState(() {
        _connecting = false;
        _ready = true;
      });
      _sendCmd('');
    } catch (e) {
      setState(() {
        _connecting = false;
        _termError = '$e';
      });
    }
  }

  void _scrollBottom() {
    if (_outScroll.hasClients) {
      _outScroll.jumpTo(_outScroll.position.maxScrollExtent);
    }
  }

  void _sendCmd(String text) {
    _session?.sendInput('$text\r\n');
  }

  void _submitInput() {
    final t = _inputCtrl.text;
    _inputCtrl.clear();
    _sendCmd(t);
  }

  Future<void> _loadDir(String path) async {
    final b = _bridge;
    if (b == null) return;
    setState(() {
      _loadingDir = true;
      _sftpError = null;
    });
    try {
      final l = await b.list(path);
      if (!mounted) return;
      setState(() {
        _listing = l;
        _cwd = l.dir;
        _loadingDir = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingDir = false;
        _sftpError = '$e';
      });
    }
  }

  Future<void> _uploadFiles(List<XFile> files) async {
    final b = _bridge;
    if (b == null) return;
    setState(() {
      _uploading = true;
      _uploadMsg = '';
    });
    for (final f in files) {
      final bytes = await f.readAsBytes();
      final name = f.name;
      final saved = await b.upload(_cwd, name, bytes);
      if (!mounted) return;
      setState(() {
        _uploadMsg = saved != null ? 'Terupload: $name' : 'Gagal upload: $name';
      });
    }
    if (!mounted) return;
    setState(() => _uploading = false);
    _loadDir(_cwd);
  }

  Future<void> _pickAndUpload() async {
    final picked = await FilePicker.pickFiles(type: FileType.any);
    if (picked.isEmpty) return;
    final files = <XFile>[];
    for (final f in picked) {
      if (f.path != null) {
        files.add(XFile(f.path!, name: f.name));
      }
    }
    if (files.isNotEmpty) await _uploadFiles(files);
  }

  Future<void> _downloadFile(TermFile file) async {
    final b = _bridge;
    if (b == null) return;
    setState(() => _sftpError = null);
    final bytes = await b.download(file.path);
    if (!mounted) return;
    if (bytes == null) {
      setState(() => _sftpError = 'Gagal unduh ${file.name}');
      return;
    }
    final dir = Directory.systemTemp;
    final out = File('${dir.path}/${file.name}');
    await out.writeAsBytes(bytes, flush: true);
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('Tersimpan: ${out.path}')));
  }

  Future<void> _newFolder() async {
    final b = _bridge;
    if (b == null) return;
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Folder baru'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: 'Nama folder'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('Buat'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    final ok = await b.mkdir('$_cwd${Platform.pathSeparator}$name');
    if (!mounted) return;
    if (ok) {
      _loadDir(_cwd);
    } else {
      setState(() => _sftpError = 'Gagal buat folder');
    }
  }

  Future<void> _deleteEntry(TermFile file) async {
    final b = _bridge;
    if (b == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Hapus?'),
        content: Text(
          'Hapus ${file.isDir ? "folder" : "file"} "${file.name}"?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    final done = await b.delete(file.path);
    if (!mounted) return;
    if (done) {
      _loadDir(_cwd);
    } else {
      setState(() => _sftpError = 'Gagal hapus ${file.name}');
    }
  }

  @override
  void dispose() {
    _session?.close();
    _tabs.dispose();
    _inputCtrl.dispose();
    _outScroll.dispose();
    super.dispose();
  }

  String _fmtSize(int b) {
    if (b >= 1024 * 1024) return '${(b / (1024 * 1024)).toStringAsFixed(1)} MB';
    if (b >= 1024) return '${(b / 1024).toStringAsFixed(1)} KB';
    return '$b B';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!widget.config.isConfigured) {
      return Scaffold(
        appBar: AppBar(
          title: const Text('Terminal'),
          leading: widget.embedded ? null : null,
        ),
        body: const Center(
          child: Padding(
            padding: EdgeInsets.all(24),
            child: Text(
              'Term-bridge belum dikonfigurasi (settings: terminalBridgeUrl).',
            ),
          ),
        ),
      );
    }
    final body = Column(
      children: [
        Material(
          color: theme.colorScheme.surfaceContainerLowest,
          child: TabBar(
            controller: _tabs,
            tabs: const [
              Tab(
                icon: Icon(Icons.terminal_rounded, size: 18),
                text: 'Terminal',
              ),
              Tab(
                icon: Icon(Icons.folder_shared_outlined, size: 18),
                text: 'Files (SFTP)',
              ),
            ],
          ),
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [_buildTerminal(theme), _buildSftp(theme)],
          ),
        ),
      ],
    );
    if (widget.embedded) {
      return Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 8, 4),
            child: Row(
              children: [
                Icon(
                  Icons.terminal_rounded,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Text(
                  'Terminal + SFTP',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Tutup panel',
                  onPressed: widget.onExit,
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
          Expanded(child: body),
        ],
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Terminal + SFTP')),
      body: body,
    );
  }

  Widget _buildTerminal(ThemeData theme) {
    return Column(
      children: [
        if (_termError != null)
          Padding(
            padding: const EdgeInsets.all(12),
            child: Text(
              _termError!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
        Expanded(
          child: Container(
            width: double.infinity,
            color: const Color(0xFF0B0E10),
            child: SingleChildScrollView(
              controller: _outScroll,
              padding: const EdgeInsets.all(10),
              child: SelectableText(
                _output.toString(),
                style: const TextStyle(
                  fontFamily: 'JetBrainsMono',
                  fontSize: 12.5,
                  height: 1.4,
                  color: Color(0xFFD4D4D4),
                ),
              ),
            ),
          ),
        ),
        if (_connecting) const LinearProgressIndicator(minHeight: 2),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          color: theme.colorScheme.surfaceContainerHighest.withOpacity(0.4),
          child: Row(
            children: [
              Text(
                r'$',
                style: TextStyle(
                  fontFamily: 'JetBrainsMono',
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 2),
              Tooltip(
                message: _ready ? 'shell aktif' : 'shell belum siap',
                child: Icon(
                  Icons.circle,
                  size: 8,
                  color: _ready
                      ? const Color(0xFF7EE081)
                      : theme.colorScheme.outline,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: CallbackShortcuts(
                  bindings: {
                    const SingleActivator(
                      LogicalKeyboardKey.keyV,
                      control: true,
                    ): () =>
                        _inputCtrl.text,
                  },
                  child: TextField(
                    controller: _inputCtrl,
                    style: const TextStyle(
                      fontFamily: 'JetBrainsMono',
                      fontSize: 12.5,
                    ),
                    decoration: const InputDecoration(
                      isDense: true,
                      border: InputBorder.none,
                      hintText: 'ketik perintah, Enter untuk kirim',
                    ),
                    onSubmitted: (_) => _submitInput(),
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Kirim',
                icon: const Icon(Icons.keyboard_return_rounded, size: 18),
                onPressed: _submitInput,
              ),
              IconButton(
                tooltip: 'Restart shell',
                icon: const Icon(Icons.refresh_rounded, size: 18),
                onPressed: () {
                  _session?.close();
                  _openTerminal();
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildSftp(ThemeData theme) {
    final listing = _listing;
    return Column(
      children: [
        // toolbar
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 8, 4),
          child: Row(
            children: [
              IconButton(
                tooltip: 'Folder induk',
                icon: const Icon(Icons.arrow_upward_rounded, size: 18),
                onPressed: listing?.parent == null
                    ? null
                    : () => _loadDir(listing!.parent!),
              ),
              TextButton(
                onPressed: _newFolder,
                child: const Text('Folder baru'),
              ),
              Expanded(
                child: Text(
                  _cwd,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontFamily: 'JetBrainsMono',
                  ),
                ),
              ),
              if (_uploading)
                const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              IconButton(
                tooltip: 'Upload file (bisa juga drag & drop)',
                icon: Icon(
                  Icons.cloud_upload_outlined,
                  color: theme.colorScheme.primary,
                ),
                onPressed: _uploading ? null : _pickAndUpload,
              ),
              IconButton(
                tooltip: 'Refresh',
                icon: const Icon(Icons.refresh_rounded, size: 18),
                onPressed: () => _loadDir(_cwd),
              ),
            ],
          ),
        ),
        if (_uploadMsg.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(_uploadMsg, style: theme.textTheme.labelSmall),
            ),
          ),
        if (_sftpError != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                _sftpError!,
                style: TextStyle(color: theme.colorScheme.error, fontSize: 12),
              ),
            ),
          ),
        Expanded(
          child: DropTarget(
            onDragEntered: (_) => setState(() => _dragHover = true),
            onDragExited: (_) => setState(() => _dragHover = false),
            onDragDone: (d) => _uploadFiles(d.files),
            child: Container(
              decoration: BoxDecoration(
                color: _dragHover
                    ? theme.colorScheme.primary.withOpacity(0.08)
                    : null,
                border: _dragHover
                    ? Border.all(color: theme.colorScheme.primary, width: 2)
                    : null,
              ),
              child: _loadingDir
                  ? const Center(child: CircularProgressIndicator())
                  : listing == null
                  ? const Center(child: Text('Memuat...'))
                  : ListView.separated(
                      itemCount: listing.items.length,
                      separatorBuilder: (_, __) => Divider(
                        height: 1,
                        color: theme.colorScheme.outlineVariant.withOpacity(
                          0.2,
                        ),
                      ),
                      itemBuilder: (ctx, i) {
                        final f = listing.items[i];
                        return ListTile(
                          dense: true,
                          leading: Icon(
                            f.isDir
                                ? Icons.folder_rounded
                                : Icons.insert_drive_file_outlined,
                            size: 18,
                            color: f.isDir ? theme.colorScheme.primary : null,
                          ),
                          title: Text(
                            f.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 13,
                              fontFamily: 'JetBrainsMono',
                            ),
                          ),
                          subtitle: f.isDir
                              ? null
                              : Text(
                                  _fmtSize(f.size),
                                  style: const TextStyle(fontSize: 11),
                                ),
                          onTap: () {
                            if (f.isDir) {
                              _loadDir(f.path);
                            } else {
                              _downloadFile(f);
                            }
                          },
                          trailing: IconButton(
                            tooltip: 'Hapus',
                            icon: const Icon(
                              Icons.delete_outline_rounded,
                              size: 18,
                            ),
                            onPressed: () => _deleteEntry(f),
                          ),
                        );
                      },
                    ),
            ),
          ),
        ),
        if (_dragHover)
          Padding(
            padding: const EdgeInsets.all(8),
            child: Text(
              'Lepaskan file di sini untuk upload ke $_cwd',
              style: TextStyle(
                color: theme.colorScheme.primary,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }
}
