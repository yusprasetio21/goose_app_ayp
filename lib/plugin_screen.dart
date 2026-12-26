import 'package:flutter/material.dart';

import 'content_viewer.dart';
import 'plugin_registry.dart';

/// Fase 1: Katalog plugin goose.
/// - Lihat plugin official (bawaan goose) + komunitas populer (MCP).
/// - Tambah plugin custom dari link GitHub + perintah instalasi.
/// - Metadata lengkap per plugin. Instalasi ke VM menyusul di Fase 2.
class PluginScreen extends StatefulWidget {
  const PluginScreen({super.key});

  @override
  State<PluginScreen> createState() => _PluginScreenState();
}

class _PluginScreenState extends State<PluginScreen> {
  List<PluginMeta> _custom = [];
  Set<String> _installed = {};
  String _query = '';
  String _filter = 'Semua'; // Semua | Terpasang | Official | Komunitas
  bool _loading = true;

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

  List<PluginMeta> get _all {
    final list = <PluginMeta>[...kOfficialRegistry, ..._custom];
    final q = _query.trim().toLowerCase();
    Iterable<PluginMeta> out = list;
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

  Future<void> _addCustomDialog() async {
    final urlC = TextEditingController();
    final nameC = TextEditingController();
    final descC = TextEditingController();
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
              'Tambah Plugin dari GitHub',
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
      author: 'Custom',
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
      category: 'Custom',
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
              // Fase 2: instalasi ke VM via agent (goose mengeksekusi + approval).
              FilledButton.icon(
                icon: const Icon(Icons.download_rounded, size: 18),
                label: Text(
                  _installed.contains(p.id)
                      ? 'Sudah terpasang di VM'
                      : 'Instal ke VM (Fase 2)',
                ),
                onPressed: _installed.contains(p.id) ? null : null,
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

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = _all;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Plugin'),
        actions: [
          IconButton(
            tooltip: 'Tambah plugin (GitHub)',
            onPressed: _addCustomDialog,
            icon: const Icon(Icons.add_link),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        heroTag: 'add_plugin',
        onPressed: _addCustomDialog,
        icon: const Icon(Icons.add_link),
        label: const Text('Dari GitHub'),
      ),
      body: Column(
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
                  'Terpasang',
                  'Official',
                  'Komunitas',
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
                : items.isEmpty
                ? Center(
                    child: Text(
                      'Tidak ada plugin.\nTambahkan dari GitHub lewat tombol bawah.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 90),
                    itemCount: items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 6),
                    itemBuilder: (context, i) {
                      final p = items[i];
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
                                  color: theme
                                      .colorScheme
                                      .surfaceContainerHighest
                                      .withOpacity(0.6),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Icon(switch (p.type) {
                                  PluginType.builtin => Icons.verified_outlined,
                                  PluginType.mcpStdio => Icons.terminal_rounded,
                                  PluginType.mcpHttp => Icons.cloud_outlined,
                                }, size: 22),
                              ),
                              if (inst)
                                Positioned(
                                  right: -2,
                                  bottom: -2,
                                  child: CircleAvatar(
                                    radius: 7,
                                    backgroundColor: theme.colorScheme.primary,
                                    child: const Icon(
                                      Icons.check,
                                      size: 10,
                                      color: Colors.white,
                                    ),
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
                                Icon(
                                  Icons.verified,
                                  size: 15,
                                  color: theme.colorScheme.primary,
                                ),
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
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
