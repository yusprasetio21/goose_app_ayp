import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'content_viewer.dart';
import 'github_plugins.dart';
import 'plugin_registry.dart';

/// Fase 1: Katalog plugin goose.
/// - Komunitas: daftar plugin MCP terpopuler di GitHub (urut bintang,
///   bisa scroll + muat lebih) -> tinggal copy URL atau tambah langsung.
/// - Tambah plugin custom dari link GitHub + perintah instalasi.
/// - Metadata lengkap per plugin. Instalasi ke VM menyusul di Fase 2.
class PluginScreen extends StatefulWidget {
  const PluginScreen({
    super.key,
    this.onInstall,
    this.onInstallPreset,
    this.extensionTab,
    this.embedded = false,
    this.onExit,
  });

  /// True = tampil sebagai panel di dalam area konten chat (tanpa AppBar).
  final bool embedded;

  /// Dipanggil saat user menekan tombol tutup panel (mode embedded).
  final VoidCallback? onExit;

  /// Dipanggil saat user menekan "Instal ke VM". Implementasi ada di
  /// main.dart: kirim prompt terstruktur ke goose agent lewat chat.
  final Future<void> Function(PluginMeta meta, Map<String, String> envValues)?
  onInstall;

  /// Fase 3: pasang beberapa plugin preset proyek sekaligus via agent.
  final Future<void> Function(List<PluginMeta> metas)? onInstallPreset;

  /// Tab Extension: konten manajemen extension goose (widget dari main).
  final Widget? extensionTab;

  @override
  State<PluginScreen> createState() => _PluginScreenState();
}

class _PluginScreenState extends State<PluginScreen> {
  List<PluginMeta> _custom = [];
  Set<String> _installed = {};
  String _query = '';
  String _filter = 'Semua'; // Semua | Terpasang | Official | Komunitas
  bool _loading = true;

  // --- GitHub: plugin MCP terpopuler (urut bintang) ---
  List<GhRepo> _ghRepos = [];
  int _ghPage = 1;
  bool _ghLoading = false;
  bool _ghLoadingMore = false;
  String? _ghError;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final custom = await PluginStore.loadCustom();
    final installed = await PluginStore.loadInstalled();
    if (!mounted) return;
    setState(() {
      _custom = custom;
      _installed = installed;
      _loading = false;
    });
  }

  Future<void> _loadGithubTop({bool reset = false}) async {
    if (_ghLoading || _ghLoadingMore) return;
    if (reset) {
      setState(() {
        _ghLoading = true;
        _ghError = null;
      });
    } else {
      setState(() => _ghLoadingMore = true);
    }
    try {
      final page = reset ? 1 : _ghPage + 1;
      final repos = await GithubPlugins.fetchTopMcp(page: page, perPage: 20);
      if (!mounted) return;
      setState(() {
        if (reset) {
          _ghRepos = repos;
        } else {
          // Hilangkan duplikat antar halaman.
          final known = _ghRepos.map((e) => e.fullName).toSet();
          _ghRepos = [
            ..._ghRepos,
            ...repos.where((r) => !known.contains(r.fullName)),
          ];
        }
        _ghPage = page;
        _ghLoading = false;
        _ghLoadingMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _ghError = '$e';
        _ghLoading = false;
        _ghLoadingMore = false;
      });
    }
  }

  void _ensureGithubLoaded() {
    if (_ghRepos.isEmpty && !_ghLoading && _ghError == null) {
      _loadGithubTop(reset: true);
    }
  }

  List<PluginMeta> get _all {
    final list = <PluginMeta>[...kOfficialRegistry, ..._custom];
    final q = _query.trim().toLowerCase();
    Iterable<PluginMeta> out = list;
    if (_filter == 'Extension') return const <PluginMeta>[];
    if (_filter == 'Preset') return const <PluginMeta>[];
    if (_filter == 'Terpasang') {
      out = out.where((p) => _installed.contains(p.id));
    } else if (_filter == 'Official') {
      out = out.where((p) => p.official);
    } else if (_filter == 'Komunitas') {
      out = out.where((p) => !p.official);
    }
    if (q.isNotEmpty) {
      out = out.where(
        (p) =>
            p.name.toLowerCase().contains(q) ||
            p.description.toLowerCase().contains(q) ||
            p.category.toLowerCase().contains(q) ||
            p.id.toLowerCase().contains(q),
      );
    }
    return out.toList();
  }

  void _copyUrl(String url) {
    Clipboard.setData(ClipboardData(text: url));
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(SnackBar(content: Text('URL dicopy: $url')));
  }

  Widget _buildPresetSection(ThemeData theme) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 6, 4, 2),
            child: Text(
              '\u26A1 Preset Proyek',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
            child: Text(
              'Satu klik untuk menyiapkan set plugin sesuai jenis proyek.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          for (final preset in kProjectPresets)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              clipBehavior: Clip.antiAlias,
              child: ListTile(
                leading: Text(
                  preset.emoji,
                  style: const TextStyle(fontSize: 26),
                ),
                title: Text(
                  preset.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  '${preset.description}\n${preset.pluginIds.length} plugin',
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                ),
                isThreeLine: true,
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _presetSheet(preset),
              ),
            ),
        ],
      ),
    );
  }

  void _presetSheet(ProjectPreset preset) {
    final all = [...kOfficialRegistry, ...kClaudeSkillsRegistry, ..._custom];
    final plugins = <PluginMeta>[];
    for (final id in preset.pluginIds) {
      for (final p in all) {
        if (p.id == id) {
          plugins.add(p);
          break;
        }
      }
    }
    final selected = <String>{
      for (final p in plugins)
        if (!_installed.contains(p.id) && p.env.isEmpty) p.id,
    };
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.of(ctx).viewInsets.bottom,
            ),
            child: SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.72,
              child: StatefulBuilder(
                builder: (ctx, setSt) => Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 4),
                      child: Row(
                        children: [
                          Text(
                            preset.emoji,
                            style: const TextStyle(fontSize: 24),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Preset: ${preset.name}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                                fontSize: 16,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Text(
                        preset.description,
                        style: TextStyle(
                          fontSize: 13,
                          color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                    const Divider(height: 20),
                    Expanded(
                      child: ListView(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        children: [
                          for (final p in plugins)
                            ListTile(
                              leading: Icon(
                                _installed.contains(p.id)
                                    ? Icons.check_circle_rounded
                                    : Icons.radio_button_unchecked,
                                color: _installed.contains(p.id)
                                    ? Colors.green
                                    : null,
                              ),
                              title: Text(p.name),
                              subtitle: Text(
                                _installed.contains(p.id)
                                    ? 'Sudah terpasang di VM'
                                    : (p.env.isEmpty
                                          ? 'Akan dipasang via agent'
                                          : 'Butuh API key - pasang manual dari katalog'),
                              ),
                              trailing:
                                  (!_installed.contains(p.id) &&
                                      p.env.isNotEmpty)
                                  ? const Icon(Icons.key_rounded, size: 18)
                                  : null,
                              onTap:
                                  (_installed.contains(p.id) ||
                                      p.env.isNotEmpty)
                                  ? null
                                  : () => setSt(() {
                                      if (selected.contains(p.id)) {
                                        selected.remove(p.id);
                                      } else {
                                        selected.add(p.id);
                                      }
                                    }),
                            ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: selected.isEmpty
                              ? null
                              : () {
                                  final cb = widget.onInstallPreset;
                                  final metas = plugins
                                      .where((p) => selected.contains(p.id))
                                      .toList();
                                  Navigator.pop(ctx);
                                  cb?.call(metas);
                                },
                          icon: const Icon(Icons.download_rounded),
                          label: Text(
                            selected.isEmpty
                                ? 'Semua plugin preset sudah terpasang'
                                : 'Pasang ${selected.length} plugin via agent',
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Future<void> _addCustomDialog({GhRepo? prefill}) async {
    final urlC = TextEditingController(text: prefill?.htmlUrl ?? '');
    final nameC = TextEditingController(
      text: prefill?.fullName.split('/').lastOrNull ?? '',
    );
    final descC = TextEditingController(text: prefill?.description ?? '');
    final cmdC = TextEditingController();

    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
          20,
          8,
          20,
          20 + MediaQuery.of(ctx).viewInsets.bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              prefill == null
                  ? 'Tambah Plugin dari GitHub'
                  : 'Tambah: ${prefill.fullName}',
              style: Theme.of(
                ctx,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 4),
            Text(
              'Plugin ini tercatat di HP kamu. Instalasi ke VM menyusul (Fase 2).',
              style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                color: Theme.of(ctx).colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: urlC,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                labelText: 'Link GitHub *',
                hintText: 'https://github.com/user/repo',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.link),
              ),
              onChanged: (v) {
                final seg = v
                    .replaceAll('https://github.com/', '')
                    .split('/')
                    .where((s) => s.trim().isNotEmpty)
                    .toList();
                if (nameC.text.isEmpty && seg.isNotEmpty) {
                  nameC.text = seg.last;
                }
              },
            ),
            const SizedBox(height: 12),
            TextField(
              controller: nameC,
              decoration: const InputDecoration(
                labelText: 'Nama plugin *',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: descC,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Deskripsi',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: cmdC,
              decoration: const InputDecoration(
                labelText: 'Perintah instalasi / jalankan (opsional)',
                hintText: 'npx -y @scope/nama-pkg  atau  uvx nama-pkg',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              icon: const Icon(Icons.add_task),
              label: const Text('Tambah ke katalog'),
              onPressed: () => Navigator.pop(ctx, true),
            ),
          ],
        ),
      ),
    );

    if (ok != true || !mounted) return;
    final url = urlC.text.trim();
    final name = nameC.text.trim();
    if (url.isEmpty || name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Link GitHub dan nama plugin wajib diisi'),
        ),
      );
      return;
    }
    final id = 'custom:${Uri.parse(url).pathSegments.lastOrNull ?? name}';
    final cmd = cmdC.text.trim();
    final parts = cmd.split(RegExp(r'\s+')).where((s) => s.isNotEmpty).toList();
    var type = PluginType.mcpStdio;
    if (cmd.startsWith('builtin:')) {
      type = PluginType.builtin;
    } else if (cmd.startsWith('http://') || cmd.startsWith('https://')) {
      type = PluginType.mcpHttp;
    }
    final meta = PluginMeta(
      id: id,
      name: name,
      description: descC.text.trim().isEmpty
          ? 'Plugin custom dari $url'
          : descC.text.trim(),
      author: prefill?.fullName.split('/').firstOrNull ?? 'Custom',
      type: type,
      command: type == PluginType.mcpHttp
          ? ''
          : (parts.isNotEmpty ? parts.first : ''),
      args: type == PluginType.mcpStdio && parts.length > 1
          ? parts.sublist(1)
          : const [],
      url: type == PluginType.mcpHttp ? cmd : '',
      source: url,
      official: false,
      category: prefill == null ? 'Custom' : 'GitHub ★${prefill.starsLabel}',
      custom: true,
    );
    setState(() => _custom = [..._custom.where((p) => p.id != id), meta]);
    await PluginStore.saveCustom(_custom);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Plugin "$name" ditambahkan ke katalog')),
      );
    }
  }

  /// Minta nilai API key (kalau plugin membutuhkan). null = user batal.
  Future<Map<String, String>?> _askEnvValues(PluginMeta p) async {
    if (p.env.isEmpty) return {};
    final controllers = {
      for (final k in p.env.keys) k: TextEditingController(),
    };
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('API key untuk ${p.name}'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              for (final k in p.env.keys)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: TextField(
                    controller: controllers[k],
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: k,
                      helperText: 'Kosongkan jika tidak punya',
                      border: const OutlineInputBorder(),
                    ),
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Lanjut instal'),
          ),
        ],
      ),
    );
    if (ok != true) return null;
    return {
      for (final e in controllers.entries)
        if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim(),
    };
  }

  Future<void> _startInstall(PluginMeta p) async {
    final fn = widget.onInstall;
    if (fn == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Buka menu plugin dari halaman chat untuk instal'),
        ),
      );
      return;
    }
    final env = await _askEnvValues(p);
    if (env == null || !mounted) return; // batal
    Navigator.of(context).pop(); // tutup sheet detail
    await fn(p, env);
  }

  Future<void> _deleteCustom(PluginMeta p) async {
    setState(() => _custom = _custom.where((x) => x.id != p.id).toList());
    await PluginStore.saveCustom(_custom);
    if (mounted) Navigator.of(context).pop();
  }

  void _openDetail(PluginMeta p) {
    final theme = Theme.of(context);
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(ctx).size.height * 0.8,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(
                      Icons.extension_rounded,
                      color: theme.colorScheme.onPrimaryContainer,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          p.name,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'v${p.version}  •  ${p.author.isEmpty ? 'tidak diketahui' : p.author}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(p.description, style: theme.textTheme.bodyMedium),
              const SizedBox(height: 14),
              _metaRow(theme, 'ID', p.id),
              _metaRow(theme, 'Tipe', p.typeLabel),
              _metaRow(theme, 'Kategori', p.category),
              if (p.runLabel.isNotEmpty)
                _metaRow(theme, 'Perintah', p.runLabel),
              if (p.env.isNotEmpty)
                _metaRow(
                  theme,
                  'Butuh env',
                  p.env.keys.map((k) => '$k=***').join(', '),
                ),
              _metaRow(
                theme,
                'Status',
                _installed.contains(p.id) ? 'Terpasang ✓' : 'Belum terpasang',
              ),
              const SizedBox(height: 10),
              if (p.source.isNotEmpty)
                OutlinedButton.icon(
                  icon: const Icon(Icons.open_in_new, size: 18),
                  label: const Text('Buka repo / dokumentasi'),
                  onPressed: () => openSmartLink(context, p.source),
                ),
              const SizedBox(height: 8),
              // Fase 2: instalasi ke VM via agent (goose mengeksekusi,
              // user approve permission di chat).
              if (p.type == PluginType.builtin)
                FilledButton.tonalIcon(
                  icon: const Icon(Icons.verified_outlined, size: 18),
                  label: const Text('Bawaan goose - sudah aktif'),
                  onPressed: null,
                )
              else
                FilledButton.icon(
                  icon: const Icon(Icons.download_rounded, size: 18),
                  label: Text(
                    _installed.contains(p.id)
                        ? 'Instal ulang ke VM'
                        : 'Instal ke VM via goose',
                  ),
                  onPressed: () => _startInstall(p),
                ),
              if (_installed.contains(p.id) && p.type != PluginType.builtin)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'Status tercatat di HP. Cek ulang: goose mcp list di VM.',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              if (p.custom) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: theme.colorScheme.error,
                  ),
                  icon: const Icon(Icons.delete_outline, size: 18),
                  label: const Text('Hapus dari katalog'),
                  onPressed: () => _deleteCustom(p),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _metaRow(ThemeData theme, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 92,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          Expanded(
            child: SelectableText(value, style: theme.textTheme.bodySmall),
          ),
        ],
      ),
    );
  }

  // --- Seksi "Terpopuler di GitHub" (tab Komunitas) ---

  Widget _buildGithubSection(ThemeData theme) {
    if (_ghLoading) {
      return const Padding(
        padding: EdgeInsets.all(32),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_ghError != null) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          children: [
            Icon(Icons.wifi_off_rounded, color: theme.colorScheme.error),
            const SizedBox(height: 8),
            Text(
              'Gagal memuat plugin populer:\n$_ghError',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              icon: const Icon(Icons.refresh, size: 18),
              label: const Text('Coba lagi'),
              onPressed: () {
                setState(() => _ghError = null);
                _loadGithubTop(reset: true);
              },
            ),
          ],
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 2),
          child: Row(
            children: [
              const Text('🔥', style: TextStyle(fontSize: 16)),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Plugin Terpopuler di GitHub',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              // Hapus label "urut ★" agar tidak overflow
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Text(
            'Baca-baca dulu: repo MCP server bintang terbanyak. '
            'Ketuk + untuk tambah ke katalog, atau copy URL-nya.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        for (final r in _ghRepos) _buildGhCard(theme, r),
        if (_ghLoadingMore)
          const Padding(
            padding: EdgeInsets.all(16),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          )
        else
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.expand_more, size: 18),
              label: const Text('Muat 20 berikutnya'),
              onPressed: () => _loadGithubTop(),
            ),
          ),
        const Divider(height: 20, indent: 16, endIndent: 16),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
          child: Text(
            'Katalog Komunitas',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildGhCard(ThemeData theme, GhRepo r) {
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 10, 8, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    r.fullName,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Icon(
                  Icons.star_rounded,
                  size: 16,
                  color: Colors.amber.shade700,
                ),
                const SizedBox(width: 3),
                Text(
                  r.starsLabel,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (r.language.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  Text(
                    r.language,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
            const SizedBox(height: 4),
            Text(
              r.description.isEmpty ? '(tanpa deskripsi)' : r.description,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Copy URL',
                  icon: const Icon(Icons.copy_rounded, size: 18),
                  onPressed: () => _copyUrl(r.htmlUrl),
                ),
                IconButton(
                  visualDensity: VisualDensity.compact,
                  tooltip: 'Buka repo',
                  icon: const Icon(Icons.open_in_new, size: 18),
                  onPressed: () => openSmartLink(context, r.htmlUrl),
                ),
                Expanded(child: Container()), // Spacer tanpa overflow
                FilledButton.tonalIcon(
                  style: FilledButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () => _addCustomDialog(prefill: r),
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Tambah'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showGh = _filter == 'Komunitas' && _query.trim().isEmpty;
    if (showGh) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ensureGithubLoaded();
      });
    }
    final items = _all;
    final body = Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
            child: TextField(
              decoration: InputDecoration(
                hintText: 'Cari plugin...',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              children: [
                for (final f in const [
                  'Semua',
                  'Extension',
                  'Terpasang',
                  'Official',
                  'Komunitas',
                  'Preset',
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(f),
                      selected: _filter == f,
                      onSelected: (_) => setState(() => _filter = f),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.fromLTRB(0, 4, 0, 90),
                    children: [
                      if (showGh) _buildGithubSection(theme),
                      if (_filter == 'Preset') _buildPresetSection(theme),
                      if (_filter == 'Extension')
                        widget.extensionTab ??
                            const Padding(
                              padding: EdgeInsets.all(24),
                              child: Text(
                                'Manajemen extension tersedia dari halaman chat.',
                              ),
                            ),
                      if (items.isEmpty &&
                          !showGh &&
                          _filter != 'Preset' &&
                          _filter != 'Extension')
                        Padding(
                          padding: const EdgeInsets.all(24),
                          child: Text(
                            'Tidak ada plugin.\nTambahkan dari GitHub lewat tombol bawah.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        )
                      else
                        for (final p in items)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(12, 3, 12, 3),
                            child: _buildCatalogCard(theme, p),
                          ),
                    ],
                  ),
          ),
        ],
      );

    if (widget.embedded) {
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
                      'Plugin',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Tambah plugin (GitHub)',
                    onPressed: () => _addCustomDialog(),
                    icon: const Icon(Icons.add_link, size: 20),
                  ),
                  IconButton(
                    tooltip: 'Tutup panel',
                    onPressed: widget.onExit,
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            Divider(
              height: 1,
              color: theme.colorScheme.outlineVariant.withOpacity(0.35),
            ),
            Expanded(child: body),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(
        title: const Text('Plugin'),
        actions: [
          IconButton(
            tooltip: 'Tambah plugin (GitHub)',
            onPressed: () => _addCustomDialog(),
            icon: const Icon(Icons.add_link),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add_plugin',
        onPressed: () => _addCustomDialog(),
        icon: const Icon(Icons.add_link),
        label: const Text('Dari GitHub'),
      ),
      body: body,
    );
  }

  Widget _buildCatalogCard(ThemeData theme, PluginMeta p) {
    final inst = _installed.contains(p.id);
    return Card(
      margin: EdgeInsets.zero,
      child: ListTile(
        onTap: () => _openDetail(p),
        leading: Stack(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: theme.colorScheme.surfaceContainerHighest.withOpacity(
                  0.6,
                ),
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(switch (p.type) {
                PluginType.builtin => Icons.verified_outlined,
                PluginType.mcpStdio => Icons.terminal_rounded,
                PluginType.mcpHttp => Icons.cloud_outlined,
                PluginType.promptPack => Icons.auto_awesome_outlined,
              }, size: 22),
            ),
            if (inst)
              Positioned(
                right: -2,
                bottom: -2,
                child: CircleAvatar(
                  radius: 7,
                  backgroundColor: theme.colorScheme.primary,
                  child: const Icon(Icons.check, size: 10, color: Colors.white),
                ),
              ),
          ],
        ),
        title: Row(
          children: [
            Flexible(
              child: Text(
                p.name,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (p.official) ...[
              const SizedBox(width: 6),
              Icon(Icons.verified, size: 15, color: theme.colorScheme.primary),
            ],
          ],
        ),
        subtitle: Text(
          p.description,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        trailing: Text(
          p.category,
          style: theme.textTheme.labelSmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}
