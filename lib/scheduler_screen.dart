import 'package:flutter/material.dart';

/// Menu Scheduler: kelola job terjadwal goose di VM (goose schedule).
/// Semua perintah dieksekusi via agent goose lewat chat (Fase-2 style):
/// user approve permission di HP, proses berjalan di VM.
class SchedulerScreen extends StatefulWidget {
  const SchedulerScreen({super.key, this.onCommand});

  /// Kirim prompt ke chat goose (implementasi di main.dart).
  final Future<void> Function(String prompt)? onCommand;

  @override
  State<SchedulerScreen> createState() => _SchedulerScreenState();
}

class _SchedulerScreenState extends State<SchedulerScreen> {
  final _idC = TextEditingController();
  final _cronC = TextEditingController(text: '0 9 * * *');
  final _recipeC = TextEditingController();
  final _paramsC = TextEditingController();
  final _manageIdC = TextEditingController();
  String _preset = '0 9 * * *';

  static const _presets = <String, String>{
    '0 9 * * *': 'Setiap hari 09:00',
    '0 18 * * *': 'Setiap hari 18:00',
    '0 9 * * 1': 'Senin 09:00 (mingguan)',
    '0 */2 * * *': 'Setiap 2 jam',
    '@hourly': 'Setiap jam',
    '0 0 1 * *': 'Tgl 1 tiap bulan',
  };

  Future<void> _send(String prompt) async {
    final fn = widget.onCommand;
    if (fn == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Buka menu Scheduler dari halaman chat')),
      );
      return;
    }
    await fn(prompt);
  }

  void _listJobs() {
    _send(
      'Jalankan perintah ini di VM dan tampilkan hasilnya apa adanya:\n'
      '```\ngoose schedule list\n```',
    );
  }

  void _addJob() {
    final id = _idC.text.trim();
    final cron = _cronC.text.trim();
    final recipe = _recipeC.text.trim();
    if (id.isEmpty || cron.isEmpty || recipe.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('ID, jadwal cron, dan recipe wajib diisi'),
        ),
      );
      return;
    }
    final params = _paramsC.text
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && l.contains('='))
        .map((l) => '--params $l')
        .join(' ');
    final cmd =
        'goose schedule add '
            '--schedule-id "$id" '
            '--cron "$cron" '
            '--recipe-source "$recipe"' +
        (params.isEmpty ? '' : ' $params');
    _send(
      'Jalankan perintah ini di VM dan laporkan hasilnya:\n'
      '```\n$cmd\n```\n'
      'Kalau berhasil, jelaskan singkat kapan job pertama akan jalan.',
    );
  }

  void _runNow() {
    final id = _manageIdC.text.trim();
    if (id.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Isi ID job dulu')));
      return;
    }
    _send(
      'Jalankan perintah ini di VM dan tampilkan hasilnya:\n'
      '```\ngoose schedule run-now "$id"\n```',
    );
  }

  void _removeJob() {
    final id = _manageIdC.text.trim();
    if (id.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Isi ID job dulu')));
      return;
    }
    _send(
      'Jalankan perintah ini di VM dan tampilkan hasilnya:\n'
      '```\ngoose schedule remove "$id"\n```',
    );
  }

  void _sessionsOfJob() {
    final id = _manageIdC.text.trim();
    if (id.isEmpty) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Isi ID job dulu')));
      return;
    }
    _send(
      'Jalankan perintah ini di VM dan rangkum hasilnya:\n'
      '```\ngoose schedule sessions "$id"\n```',
    );
  }

  @override
  void dispose() {
    _idC.dispose();
    _cronC.dispose();
    _recipeC.dispose();
    _paramsC.dispose();
    _manageIdC.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Scheduler')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Row(
                children: [
                  Icon(
                    Icons.info_outline,
                    size: 20,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Job berjalan di VM sesuai jadwal (cron) memakai recipe '
                      'goose. HP tidak perlu online saat job jalan - buka '
                      'riwayatnya nanti. Hemat kuota!',
                      style: theme.textTheme.bodySmall,
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.list_alt, size: 18),
            label: const Text('Lihat daftar job di VM'),
            onPressed: _listJobs,
          ),
          const SizedBox(height: 16),
          Text(
            'Tambah Job Terjadwal',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _idC,
            decoration: const InputDecoration(
              labelText: 'ID job *',
              hintText: 'mis. backup-malam',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Text('Jadwal', style: theme.textTheme.labelSmall),
          const SizedBox(height: 4),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final e in _presets.entries)
                ChoiceChip(
                  label: Text(e.value, style: const TextStyle(fontSize: 11)),
                  selected: _preset == e.key,
                  onSelected: (_) => setState(() {
                    _preset = e.key;
                    _cronC.text = e.key;
                  }),
                ),
            ],
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _cronC,
            decoration: const InputDecoration(
              labelText: 'Cron expression *',
              hintText: '0 9 * * *',
              border: OutlineInputBorder(),
              isDense: true,
              helperText: 'format: menit jam tanggal bulan hari',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _recipeC,
            decoration: const InputDecoration(
              labelText: 'Recipe source (path di VM) *',
              hintText: r'C:\Users\Admin\goose-recipes\backup.yaml',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _paramsC,
            maxLines: 2,
            decoration: const InputDecoration(
              labelText: 'Params (opsional, 1 per baris KEY=VALUE)',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: const Icon(Icons.schedule, size: 18),
            label: const Text('Pasang job ini di VM'),
            onPressed: _addJob,
          ),
          const Divider(height: 28),
          Text(
            'Kelola Job',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _manageIdC,
            decoration: const InputDecoration(
              labelText: 'ID job',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            children: [
              OutlinedButton.icon(
                icon: const Icon(Icons.play_arrow, size: 18),
                label: const Text('Jalankan sekarang'),
                onPressed: _runNow,
              ),
              OutlinedButton.icon(
                icon: const Icon(Icons.history, size: 18),
                label: const Text('Riwayat sesi'),
                onPressed: _sessionsOfJob,
              ),
              OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: theme.colorScheme.error,
                ),
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('Hapus job'),
                onPressed: _removeJob,
              ),
            ],
          ),
        ],
      ),
    );
  }
}
