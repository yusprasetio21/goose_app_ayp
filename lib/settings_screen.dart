import 'package:flutter/material.dart';

import 'settings_store.dart';

/// Layar pengaturan. Bagian model hanya butuh NAMA model (cukup `glm-5.3-flash`
/// dsb) karena provider/model config sudah ada di bridge goose yang remote.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.settings,
    this.discoverModels,
    this.onApplyModel,
    this.embedded = false,
    this.onExit,
  });

  /// True = tampil sebagai panel di dalam area konten chat (tanpa AppBar).
  final bool embedded;

  /// Dipanggil saat user menekan tombol tutup panel / Simpan (mode embedded).
  final VoidCallback? onExit;

  final Settings settings;

  /// Kalau diisi, layar ini menampilkan daftar model yang ada di bridge
  /// goose secara live (dipanggil oleh main dengan koneksi/client aktif).
  final Future<List<ModelConfig>> Function()? discoverModels;

  /// Dipanggil setelah user menekan "Simpan" dengan model terpilih - beri
  /// tahu main untuk menerapkan model ke sesi chat TANPA restart aplikasi.
  final Future<bool> Function(String modelId)? onApplyModel;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _url;
  late final TextEditingController _token;
  late final TextEditingController _cwd;
  bool _showToken = false;
  late String _selectedModel;
  List<ModelConfig>? _discovered;
  bool _discovering = false;
  String? _discoverError;

  @override
  void initState() {
    super.initState();
    _url = TextEditingController(text: widget.settings.serverUrl);
    _token = TextEditingController(text: widget.settings.token);
    _cwd = TextEditingController(text: widget.settings.cwd);
    _selectedModel = widget.settings.selectedModel;
    if (widget.discoverModels != null) {
      _discover();
    }
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    _cwd.dispose();
    super.dispose();
  }

  Future<void> _discover() async {
    final fn = widget.discoverModels;
    if (fn == null) return;
    setState(() {
      _discovering = true;
      _discoverError = null;
    });
    try {
      final found = await fn();
      if (!mounted) return;
      setState(() {
        _discovered = found;
        _discovering = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _discovering = false;
        _discoverError = '$e';
      });
    }
  }

  List<ModelConfig> get _allModels {
    final merged = <ModelConfig>[];
    final seen = <String>{};
    final sources = [...?_discovered, ...widget.settings.models];
    for (final m in sources) {
      if (m.id.isEmpty || seen.contains(m.id)) continue;
      seen.add(m.id);
      merged.add(m);
    }
    merged.sort((a, b) {
      final bridge = (b.fromBridge ? 1 : 0).compareTo(a.fromBridge ? 1 : 0);
      if (bridge != 0) return bridge;
      return a.name.toLowerCase().compareTo(b.name.toLowerCase());
    });
    return merged;
  }

  Future<void> _save() async {
    await widget.settings.update(
      serverUrl: _url.text.trim(),
      token: _token.text.trim(),
      cwd: _cwd.text.trim(),
    );
    widget.settings.selectModel(_selectedModel);
    await widget.settings.save();
    if (!mounted) return;
    if (widget.onApplyModel != null && _selectedModel.isNotEmpty) {
      await widget.onApplyModel!(_selectedModel);
    }
    if (!mounted) return;
    if (widget.embedded) {
      widget.onExit?.call();
    } else {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);

    final list = ListView(
        padding: const EdgeInsets.all(16),
        children: [
          // Server section
          Text(
            '🔌 KONEKSI SERVER',
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Host goose serve bisa diganti kapan saja — kalau tunnel/bridge '
            'restart dan domainnya berubah, tinggal isi yang baru di sini.',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _url,
            keyboardType: TextInputType.url,
            decoration: const InputDecoration(
              labelText: 'Host / Domain server goose',
              hintText:
                  'https://xyz.trycloudflare.com  atau  http://192.168.1.10:3284',
              border: OutlineInputBorder(),
              helperText:
                  'http/https otomatis jadi ws/wss, endpoint /acp ditambahkan otomatis',
            ),
          ),
          const SizedBox(height: 16),
          TextField(
            controller: _token,
            obscureText: !_showToken,
            decoration: InputDecoration(
              labelText: 'Secret key (GOOSE_SERVER__SECRET_KEY)',
              border: const OutlineInputBorder(),
              suffixIcon: IconButton(
                icon: Icon(
                  _showToken ? Icons.visibility_off : Icons.visibility,
                ),
                onPressed: () => setState(() => _showToken = !_showToken),
              ),
            ),
          ),
          const SizedBox(height: 24),

          // Model section
          Text(
            '🤖 MODEL',
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Cukup nama model (sama seperti di goose desktop). Daftar diambil '
            'otomatis dari bridge goose — kalau tidak ada, tambahkan manual '
            'pakai nama persis seperti di config VM (mis. glm-5.3-flash).',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          Card(
            elevation: 0,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
              side: BorderSide(
                color: theme.colorScheme.outlineVariant.withOpacity(0.3),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        Icons.memory_rounded,
                        size: 18,
                        color: theme.colorScheme.primary,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Model Aktif',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      if (_discovering)
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      else
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: 'Ambil ulang daftar dari bridge',
                          onPressed: _discover,
                          icon: const Icon(Icons.refresh_rounded, size: 18),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  if (_discoverError != null) ...[
                    _infoBox(
                      theme,
                      Icons.wifi_off_rounded,
                      'Gagal ambil daftar model: $_discoverError',
                    ),
                  ],
                  ..._buildModelList(theme),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: _showAddModelDialog,
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: const Text('Tambah Model Manual'),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 24),

          // Working directory section
          Text(
            '📁 WORKING DIRECTORY',
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _cwd,
            decoration: const InputDecoration(
              labelText: 'Folder kerja di mesin goose (path absolut)',
              hintText: r'C:\Users\ayp\Documents\FLUTTER',
              border: OutlineInputBorder(),
              helperText:
                  'Path di VM/server tempat goose bekerja, bukan path di HP',
            ),
          ),
          const SizedBox(height: 24),

          FilledButton.icon(
            onPressed: _save,
            icon: const Icon(Icons.save_outlined),
            label: const Text('Simpan'),
          ),
          const SizedBox(height: 12),
          Text(
            'Ganti model cukup pilih di sini lalu Simpan — chat jalan terus '
            'dengan model baru, TIDAK perlu restart aplikasi atau sesi.',
            style: theme.textTheme.bodySmall,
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
                      'Pengaturan',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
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
            Expanded(child: list),
          ],
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: list,
    );
  }

  List<Widget> _buildModelList(ThemeData theme) {
    final models = _allModels;
    if (models.isEmpty) {
      if (_discovering) {
        return const [
          Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Center(
              child: SizedBox(
                width: 22,
                height: 22,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
          ),
        ];
      }
      return [
        _infoBox(
          theme,
          Icons.info_outline_rounded,
          'Belum ada model. Tekan 🔄 untuk ambil dari bridge, '
          'atau "Tambah Model Manual".',
        ),
      ];
    }
    return [
      for (final model in models)
        RadioListTile<String>(
          dense: true,
          value: model.id,
          groupValue: _selectedModel,
          onChanged: (val) => setState(() => _selectedModel = val ?? ''),
          contentPadding: EdgeInsets.zero,
          title: Text(
            model.name,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                model.id,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              if (model.description.isNotEmpty)
                Text(model.description, style: theme.textTheme.bodySmall),
            ],
          ),
        ),
    ];
  }

  Widget _infoBox(ThemeData theme, IconData icon, String text) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      margin: const EdgeInsets.only(bottom: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withOpacity(0.3),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }

  void _showAddModelDialog() {
    final nameController = TextEditingController();
    final descController = TextEditingController();

    showDialog<void>(
      context: context,
      builder: (ctx) {
        final theme = Theme.of(ctx);
        return AlertDialog(
          title: const Text('Tambah Model'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Cukup isi NAMA model persis seperti di goose desktop '
                  '(mis. qwen4-35b-a3b, glm-5.3-flash). Provider tidak perlu '
                  'diisi — bridge goose yang menanganinya.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: nameController,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Nama Model *',
                    hintText: 'glm-5.3-flash',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: descController,
                  maxLines: 2,
                  decoration: const InputDecoration(
                    labelText: 'Deskripsi (opsional)',
                    hintText: 'Model ini bagus untuk...',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Batal'),
            ),
            FilledButton(
              onPressed: () {
                final name = nameController.text.trim();
                if (name.isEmpty) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Nama model wajib diisi')),
                  );
                  return;
                }
                setState(() {
                  widget.settings.upsertModel(
                    ModelConfig(
                      id: name,
                      name: name,
                      description: descController.text.trim(),
                    ),
                  );
                  _selectedModel = name;
                });
                Navigator.pop(ctx);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(
                    content: Text('Model "$name" ditambahkan ✓'),
                    backgroundColor: theme.colorScheme.primary,
                  ),
                );
              },
              child: const Text('Tambah'),
            ),
          ],
        );
      },
    );
  }
}
