import 'package:flutter/material.dart';

import 'settings_store.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.settings});

  final Settings settings;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _url;
  late final TextEditingController _token;
  late final TextEditingController _cwd;
  bool _showToken = false;
  int _selectedModelIndex = 0;

  @override
  void initState() {
    super.initState();
    _url = TextEditingController(text: widget.settings.serverUrl);
    _token = TextEditingController(text: widget.settings.token);
    _cwd = TextEditingController(text: widget.settings.cwd);
    _selectedModelIndex = widget.settings.selectedModelIndex;
  }

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    _cwd.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    widget.settings
      ..serverUrl = _url.text.trim()
      ..token = _token.text.trim()
      ..cwd = _cwd.text.trim()
      ..selectedModelIndex = _selectedModelIndex;
    await widget.settings.save();
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    
    return Scaffold(
      appBar: AppBar(title: const Text('Pengaturan')),
      body: ListView(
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
            '🤖 MODEL & PROVIDER',
            style: theme.textTheme.labelLarge?.copyWith(
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.primary,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Pilih model untuk sesi baru. Bridge harus support dynamic models.',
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
                        Icons.tune_rounded,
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
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (widget.settings.models.isEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest.withOpacity(0.3),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.info_outline_rounded,
                            size: 18,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Tidak ada model dari bridge. Gunakan default atau tambahkan manual.',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ] else ...[
                    ...widget.settings.models.asMap().entries.map((entry) {
                      final index = entry.key;
                      final model = entry.value;
                      return ListTile(
                        leading: Radio<int>(
                          value: index,
                          groupValue: _selectedModelIndex,
                          onChanged: (val) {
                            if (val != null) {
                              setState(() {
                                _selectedModelIndex = val;
                              });
                            }
                          },
                        ),
                        title: Text(
                          model.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${model.provider} · ${model.modelId}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            if (model.description.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                model.description,
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ],
                        ),
                      );
                    }),
                  ],
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () {
                      // TODO: Add custom model dialog
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(
                          content: Text('Fitur tambah model manual soon™'),
                        ),
                      );
                    },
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
            label: const Text('Simpan & sambung ulang'),
          ),
          const SizedBox(height: 12),
          Text(
            'Tips: kalau kamu jalankan `goose serve` tanpa secret '
            '(--dangerously-unauthenticated) untuk tes lokal, biarkan secret kosong.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
  
  void _selectedIndexChanged(int? newValue) {
    if (newValue != null) {
      setState(() {
        _selectedModelIndex = newValue;
      });
    }
  }
}
