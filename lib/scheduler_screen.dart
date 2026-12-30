import 'dart:convert';

import 'package:flutter/material.dart';

/// Preset jadwal cron (dipakai menu scheduler & sheet cepat di chat).
const Map<String, String> kSchedulePresets = {
  '0 9 * * *': 'Setiap hari 09:00',
  '0 18 * * *': 'Setiap hari 18:00',
  '0 9 * * 1': 'Senin 09:00 (mingguan)',
  '0 */2 * * *': 'Setiap 2 jam',
  '@hourly': 'Setiap jam',
  '0 0 1 * *': 'Tgl 1 tiap bulan',
};

/// Menu Scheduler: kelola job terjadwal goose di VM (goose schedule).
/// Semua perintah dieksekusi via agent goose lewat chat (Fase-2 style):
/// user approve permission di HP, proses berjalan di VM.
///
/// Fase update:
/// - Tabel "Daftar Job Terjadwal" (No, Nama, Waktu, Status) di bawah
///   tombol simpan - data via agent (goose schedule list) dibalas JSON.
/// - [showQuickScheduleSheet]: jadwalkan langsung dari dalam chat
///   (icon scheduler di topbar) tanpa buka menu penuh.
class SchedulerScreen extends StatefulWidget {
  const SchedulerScreen({
    super.key,
    this.onCommand,
    this.onCommandWithResult,
    this.embedded = false,
    this.onExit,
  });

  /// True = tampil sebagai panel di dalam area konten chat (tanpa AppBar).
  final bool embedded;

  /// Dipanggil saat user menekan tombol tutup panel (mode embedded).
  final VoidCallback? onExit;

  /// Kirim prompt ke chat goose (implementasi di main.dart).
  final Future<void> Function(String prompt)? onCommand;

  /// Kirim prompt dan ambil balasan teks assistant terakhir (untuk tabel job).
  final Future<String?> Function(String prompt)? onCommandWithResult;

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

  List<Map<String, dynamic>> _jobs = const [];
  bool _jobsLoading = false;
  String? _jobsError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.onCommandWithResult != null) _loadJobs();
    });
  }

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

  // ---------------------------------------------------------------------------
  // Tabel daftar job (No, Nama, Waktu, Status)
  // ---------------------------------------------------------------------------

  Future<void> _loadJobs() async {
    final fn = widget.onCommandWithResult;
    if (fn == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Buka menu Scheduler dari halaman chat dulu'),
        ),
      );
      return;
    }
    setState(() {
      _jobsLoading = true;
      _jobsError = null;
    });
    final raw = await fn(
      'Jalankan perintah ini di VM:\n'
      '```\ngoose schedule list\n```\n'
      'Lalu balas HANYA sebuah JSON array (tanpa penjelasan, tanpa markdown, '
      'tanpa fence) berisi semua job dengan format:\n'
      '[{"id": "nama-job", "cron": "0 9 * * *", "next_run": "...", '
      '"status": "aktif"}]\n'
      'Isi next_run kalau ada di output, kalau tidak ada isi string kosong. '
      'Kalau tidak ada job sama sekali, balas persis: []',
    );
    if (!mounted) return;
    if (raw == null) {
      setState(() {
        _jobsLoading = false;
        _jobsError = 'Gagal memuat - masih ada proses berjalan / belum konek';
      });
      return;
    }
    final jobs = _parseJobs(raw);
    setState(() {
      _jobsLoading = false;
      _jobs = jobs;
      _jobsError = null;
    });
  }

  List<Map<String, dynamic>> _parseJobs(String raw) {
    var t = raw.trim();
    final fence = RegExp(
      r'```(?:json)?\s*([\s\S]*?)```',
      caseSensitive: false,
    ).firstMatch(t);
    if (fence != null) t = (fence.group(1) ?? '').trim();
    final start = t.indexOf('[');
    final end = t.lastIndexOf(']');
    if (start < 0 || end <= start) return const [];
    try {
      final decoded = jsonDecode(t.substring(start, end + 1));
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList();
      }
    } catch (_) {}
    return const [];
  }

  String _jobTimeLabel(Map<String, dynamic> j) {
    final cron = '${j['cron'] ?? ''}'.trim();
    final next = '${j['next_run'] ?? j['nextRun'] ?? ''}'.trim();
    final preset = kSchedulePresets[cron];
    final parts = <String>[
      if (preset != null) preset else if (cron.isNotEmpty) cron else '-',
      if (next.isNotEmpty) 'next: $next',
    ];
    return parts.join('\n');
  }

  Widget _cell(String text, {bool header = false, Color? color}) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          height: 1.3,
          fontWeight: header ? FontWeight.w700 : FontWeight.w500,
          color: color,
        ),
      ),
    );
  }

  Widget _statusCell(Map<String, dynamic> j) {
    final s = '${j['status'] ?? 'aktif'}'.trim().toLowerCase();
    final Color c;
    final IconData ic;
    if (s.contains('pause') || s.contains('nonakt') || s.contains('stop')) {
      c = Colors.orange;
      ic = Icons.pause_circle_outline;
    } else if (s.contains('gagal') ||
        s.contains('error') ||
        s.contains('fail')) {
      c = Colors.red;
      ic = Icons.error_outline;
    } else {
      c = Colors.green;
      ic = Icons.check_circle_outline;
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(ic, size: 14, color: c),
          const SizedBox(width: 5),
          Text(
            s.isEmpty ? 'aktif' : s,
            style: TextStyle(
              fontSize: 12.5,
              color: c,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildJobsSection(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: Text(
                'Daftar Job Terjadwal',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
            IconButton(
              tooltip: 'Refresh daftar job',
              icon: _jobsLoading
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.refresh, size: 20),
              onPressed: _jobsLoading ? null : _loadJobs,
            ),
          ],
        ),
        if (_jobsError != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  size: 16,
                  color: theme.colorScheme.error,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    _jobsError!,
                    style: TextStyle(
                      fontSize: 12.5,
                      color: theme.colorScheme.error,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _jobsLoading ? null : _loadJobs,
                  child: const Text('Coba lagi'),
                ),
              ],
            ),
          ),
        if (_jobs.isEmpty && _jobsError == null && !_jobsLoading)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Text(
              'Belum ada job terjadwal. Isi form di atas, tekan simpan, '
              'lalu tekan refresh.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        if (_jobsLoading && _jobs.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
                SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Memuat daftar job via agent... (cek chat kalau diminta '
                    'approve izin)',
                    style: TextStyle(fontSize: 12.5),
                  ),
                ),
              ],
            ),
          ),
        if (_jobs.isNotEmpty)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Table(
              border: TableBorder.all(
                color: theme.dividerColor,
                borderRadius: BorderRadius.circular(8),
              ),
              columnWidths: const {
                0: IntrinsicColumnWidth(),
                1: IntrinsicColumnWidth(),
                2: IntrinsicColumnWidth(),
                3: IntrinsicColumnWidth(),
              },
              defaultVerticalAlignment: TableCellVerticalAlignment.middle,
              children: [
                TableRow(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primary.withOpacity(0.07),
                  ),
                  children: [
                    _cell('No', header: true),
                    _cell('Nama Job', header: true),
                    _cell('Waktu', header: true),
                    _cell('Status', header: true),
                  ],
                ),
                for (var i = 0; i < _jobs.length; i++)
                  TableRow(
                    children: [
                      _cell('${i + 1}'),
                      _cell('${_jobs[i]['id'] ?? '-'}'),
                      _cell(_jobTimeLabel(_jobs[i])),
                      _statusCell(_jobs[i]),
                    ],
                  ),
              ],
            ),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Form + aksi lama
  // ---------------------------------------------------------------------------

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
    final list = ListView(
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
              for (final e in kSchedulePresets.entries)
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
          // Tabel daftar job: tepat di bawah tombol simpan.
          _buildJobsSection(theme),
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
          const SizedBox(height: 8),
          OutlinedButton.icon(
            icon: const Icon(Icons.list_alt, size: 18),
            label: const Text('Output mentah: goose schedule list di chat'),
            onPressed: _listJobs,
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
                      'Scheduler',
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
      appBar: AppBar(title: const Text('Scheduler')),
      body: list,
    );
  }
}

// ---------------------------------------------------------------------------
// Sheet cepat: jadwalkan tugas langsung dari dalam chat
// ---------------------------------------------------------------------------

/// Dipanggil dari icon scheduler di topbar chat: user tinggal isi waktu +
/// perintah, agent yang membuat recipe dan mendaftarkan job di VM.
Future<void> showQuickScheduleSheet(
  BuildContext context, {
  required Future<void> Function(String prompt) onCommand,
  VoidCallback? onOpenManager,
  String? suggestedName,
}) {
  final idC = TextEditingController(text: suggestedName ?? '');
  final cronC = TextEditingController(text: '0 9 * * *');
  final taskC = TextEditingController();
  var preset = '0 9 * * *';

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    builder: (ctx) {
      void submit() {
        final cron = cronC.text.trim();
        final task = taskC.text.trim();
        if (cron.isEmpty || task.isEmpty) {
          ScaffoldMessenger.of(ctx).showSnackBar(
            const SnackBar(content: Text('Isi jadwal dan perintah dulu')),
          );
          return;
        }
        final id = idC.text.trim().isEmpty
            ? 'job-${DateTime.now().millisecondsSinceEpoch % 100000}'
            : idC.text.trim();
        final prompt =
            'TUGAS: buat job scheduler goose dari sesi chat ini. '
            'Kerjakan berurutan tanpa bertanya ulang.\n'
            '1. Buat folder C:\\Users\\Admin\\goose-recipes kalau belum ada.\n'
            '2. Buat file recipe YAML C:\\Users\\Admin\\goose-recipes\\$id.yaml '
            '(format recipe goose: id, title, instructions). Isi instructions '
            'dengan tugas berikut (boleh dirapikan, jangan ubah maksudnya):\n'
            '---\n$task\n---\n'
            '3. Daftarkan job: cek dulu "goose schedule add --help" untuk '
            'syntax yang benar, lalu jalankan:\n'
            'goose schedule add --schedule-id "$id" --cron "$cron" '
            '--recipe-source "C:\\Users\\Admin\\goose-recipes\\$id.yaml"\n'
            '4. Verifikasi dengan "goose schedule list" lalu laporkan ringkas: '
            'nama job, jadwal, dan kapan pertama kali jalan.';
        Navigator.pop(ctx);
        onCommand(prompt);
      }

      return Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: StatefulBuilder(
          builder: (ctx, setSt) => SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.schedule_outlined, size: 20),
                      const SizedBox(width: 8),
                      const Expanded(
                        child: Text(
                          'Jadwalkan dari Chat',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      if (onOpenManager != null)
                        TextButton(
                          onPressed: () {
                            Navigator.pop(ctx);
                            onOpenManager();
                          },
                          child: const Text('Kelola semua job'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'Agent akan membuat recipe + mendaftarkan job di VM '
                    'otomatis. Job tetap jalan walau HP offline.',
                    style: Theme.of(ctx).textTheme.bodySmall,
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: idC,
                    decoration: const InputDecoration(
                      labelText: 'Nama job (opsional)',
                      hintText: 'mis. laporan-pagi',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final e in kSchedulePresets.entries)
                        ChoiceChip(
                          label: Text(
                            e.value,
                            style: const TextStyle(fontSize: 11),
                          ),
                          selected: preset == e.key,
                          onSelected: (_) => setSt(() {
                            preset = e.key;
                            cronC.text = e.key;
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: cronC,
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
                    controller: taskC,
                    maxLines: 3,
                    minLines: 2,
                    decoration: const InputDecoration(
                      labelText: 'Perintah / instruksi job *',
                      hintText:
                          'mis. rangkum email masuk hari ini lalu simpan ke '
                          'laporan-harian.md',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      icon: const Icon(Icons.schedule, size: 18),
                      label: const Text('Jadwalkan sekarang'),
                      onPressed: submit,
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
