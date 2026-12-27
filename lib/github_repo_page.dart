import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'content_viewer.dart';
import 'github_plugins.dart';
import 'mermaid_viewer.dart';

/// Viewer repo GitHub NATIVE: header info + README dirender dengan
/// tipografi aplikasi (besar & nyaman dibaca) - pengganti webview yang
/// tampilannya kecil-kecil.
class GithubRepoPage extends StatefulWidget {
  const GithubRepoPage({super.key, required this.repoUrl});

  final String repoUrl;

  /// Parse URL github.com/owner/repo. null kalau bukan URL repo root.
  static (String owner, String repo)? parse(String url) {
    final u = Uri.tryParse(url.trim());
    if (u == null) return null;
    if (u.host != 'github.com' && u.host != 'www.github.com') return null;
    final seg = u.pathSegments.where((s) => s.trim().isNotEmpty).toList();
    if (seg.length < 2) return null;
    return (seg[0], seg[1].replaceAll(RegExp(r'\.git$'), ''));
  }

  @override
  State<GithubRepoPage> createState() => _GithubRepoPageState();
}

class _GithubRepoPageState extends State<GithubRepoPage> {
  GhRepoInfo? _info;
  String _readme = '';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final parsed = GithubRepoPage.parse(widget.repoUrl);
    if (parsed == null) {
      setState(() {
        _loading = false;
        _error = 'Bukan URL repo GitHub: ${widget.repoUrl}';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    final (owner, repo) = parsed;
    String? err;
    try {
      final info = await GithubPlugins.fetchRepoInfo(owner, repo);
      if (!mounted) return;
      setState(() => _info = info);
    } catch (e) {
      err = '$e';
    }
    try {
      final md = await GithubPlugins.fetchReadme(owner, repo);
      if (!mounted) return;
      setState(() {
        _readme = md.length > 60000 ? md.substring(0, 60000) : md;
      });
    } catch (_) {
      // README boleh kosong (repo tanpa README).
    }
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = err;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          _info?.fullName ??
              GithubRepoPage.parse(widget.repoUrl)?.$2 ??
              'GitHub',
        ),
        actions: [
          IconButton(
            tooltip: 'Copy URL',
            icon: const Icon(Icons.copy_rounded),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: widget.repoUrl));
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text('URL dicopy: ${widget.repoUrl}')),
              );
            },
          ),
          IconButton(
            tooltip: 'Buka di Web View',
            icon: const Icon(Icons.open_in_browser_rounded),
            onPressed: () {
              Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ContentViewerPage(url: widget.repoUrl),
                ),
              );
            },
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : (_error != null && _info == null)
          ? _buildError(theme)
          : _buildBody(theme),
    );
  }

  Widget _buildError(ThemeData theme) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_rounded,
              size: 40,
              color: theme.colorScheme.error,
            ),
            const SizedBox(height: 12),
            Text(
              'Gagal memuat repo:\n$_error',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyMedium,
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Coba lagi'),
              onPressed: _load,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildBody(ThemeData theme) {
    final info = _info;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
      children: [
        if (info != null) ...[
          Row(
            children: [
              Icon(Icons.code_rounded, color: Colors.orange, size: 20),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  info.fullName,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          if (info.description.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text(info.description, style: theme.textTheme.bodyMedium),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _chip(theme, Icons.star_rounded, info.starsLabel),
              if (info.forks > 0)
                _chip(theme, Icons.call_split_rounded, '${info.forks}'),
              if (info.language.isNotEmpty)
                _chip(theme, Icons.terminal_rounded, info.language),
              if (info.license.isNotEmpty)
                _chip(theme, Icons.gavel_rounded, info.license),
              if (info.updatedLabel.isNotEmpty)
                _chip(theme, Icons.update_rounded, info.updatedLabel),
            ],
          ),
          const Divider(height: 28),
        ],
        Text(
          'README',
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 8),
        if (_readme.trim().isEmpty)
          Text(
            '(repo ini tidak punya README atau gagal dimuat)',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          )
        else
          MarkdownWithDiagrams(text: _readme),
      ],
    );
  }

  Widget _chip(ThemeData theme, IconData icon, String label) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withOpacity(0.6),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 5),
          Text(
            label,
            style: theme.textTheme.labelMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}
