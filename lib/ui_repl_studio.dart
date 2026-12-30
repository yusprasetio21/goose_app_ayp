/// Studio UI Replication Goose Aye.
///
/// Satu layar untuk: nama/deskripsi UI, lampirkan screenshot referensi,
/// pilih teknologi (HTML+CSS / Tailwind / Bootstrap) & target device,
/// lalu "Replikasi UI". Hasil berupa HTML yang langsung tampil di preview.
/// Enter = kirim, Shift+Enter = baris baru.
library;

import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'ui_repl.dart';
import 'ui_repl_store.dart';

class UiReplStudioPage extends StatefulWidget {
  const UiReplStudioPage({
    super.key,
    this.initialName = '',
    this.embedded = false,
    this.onExit,
    this.onResult,
  });

  final String initialName;

  /// True = tampil sebagai panel di dalam area chat (bukan halaman penuh
  /// dengan AppBar sendiri). Tombol Batal memanggil [onExit].
  final bool embedded;

  /// Dipanggil saat user menekan Batal / menutup panel (mode embedded).
  final VoidCallback? onExit;

  /// Dipanggil dengan hasil replikasi (mode embedded, alih-alih Navigator.pop).
  final ValueChanged<UiReplResult>? onResult;

  @override
  State<UiReplStudioPage> createState() => _UiReplStudioPageState();
}

class _UiReplStudioPageState extends State<UiReplStudioPage> {
  late final TextEditingController _name;
  final TextEditingController _desc = TextEditingController();
  final FocusNode _nameFocus = FocusNode();

  String _framework = kUiReplFrameworks.first;
  String _device = kUiReplDevices.first;
  bool _includeJs = true;
  final List<UiReplImage> _images = [];
  bool _picking = false;
  List<UiReplHistoryItem> _history = const [];
  bool _historyOpen = false;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: widget.initialName);
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final h = await UiReplStore.load();
    if (mounted) setState(() => _history = h);
  }

  @override
  void dispose() {
    _name.dispose();
    _desc.dispose();
    _nameFocus.dispose();
    super.dispose();
  }

  bool get _canSubmit => _name.text.trim().isNotEmpty;

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      _nameFocus.requestFocus();
      return;
    }
    _finish(
      UiReplResult(
        name: name,
        description: _desc.text.trim(),
        output: 'HTML',
        framework: _framework,
        device: _device,
        images: List<UiReplImage>.from(_images),
        includeJs: _includeJs,
      ),
    );
  }

  void _finish(UiReplResult r) {
    if (widget.embedded) {
      final cb = widget.onResult;
      if (cb != null) {
        cb(r);
      } else {
        widget.onExit?.call();
      }
      return;
    }
    Navigator.of(context).pop(r);
  }

  Future<void> _pickImages() async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      try {
        final picked = await ImagePicker().pickMultiImage(
          maxWidth: 1600,
          maxHeight: 1600,
          imageQuality: 85,
        );
        for (final x in picked) {
          final bytes = await x.readAsBytes();
          if (!mounted) return;
          setState(() {
            _images.add(
              UiReplImage(
                name: x.name,
                bytes: bytes,
                mime: x.mimeType ?? _mimeOf(x.name),
              ),
            );
          });
        }
        if (picked.isNotEmpty) return;
      } catch (_) {
        // Desktop: galeri ImagePicker tidak selalu tersedia -> file picker.
      }
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp', 'gif'],
      );
      for (final f in files) {
        if (f.path == null) continue;
        try {
          final bytes = await File(f.path!).readAsBytes();
          if (!mounted) return;
          setState(() {
            _images.add(
              UiReplImage(name: f.name, bytes: bytes, mime: _mimeOf(f.name)),
            );
          });
        } catch (_) {}
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Gagal memilih gambar: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  String _mimeOf(String name) {
    final n = name.toLowerCase();
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.webp')) return 'image/webp';
    if (n.endsWith('.gif')) return 'image/gif';
    return 'image/jpeg';
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = cs.surfaceContainerHighest.withOpacity(isDark ? 0.35 : 0.6);

    InputDecoration deco(String hint) => InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(
            fontSize: 13,
            color: cs.onSurfaceVariant.withOpacity(0.8),
          ),
          filled: true,
          fillColor: fill,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
          contentPadding:
              const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        );

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Text(
          'UI Replication',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        Text(
          'Ubah screenshot / deskripsi jadi halaman HTML',
          style: TextStyle(
            fontSize: 11.5,
            color: cs.onSurfaceVariant,
            fontWeight: FontWeight.w400,
          ),
        ),
      ],
    );

    // Mode embedded: tata letak panel di dalam area konten chat.
    Widget buildHeader(bool embedded) {
      if (!embedded) return header;
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
        child: Row(
          children: [
            Expanded(child: header),
            IconButton(
              tooltip: 'Tutup panel',
              onPressed: widget.onExit,
              icon: const Icon(Icons.close_rounded, size: 20),
            ),
          ],
        ),
      );
    }

    final content = ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
        children: [
          _sectionLabel(cs, 'NAMA DESAIN'),
          const SizedBox(height: 8),
          TextField(
            controller: _name,
            focusNode: _nameFocus,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            decoration: deco('Landing page SaaS / Dashboard admin'),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          _sectionLabel(cs, 'DESKRIPSI / KEBUTUHAN (boleh copas)'),
          const SizedBox(height: 8),
          TextField(
            controller: _desc,
            minLines: 4,
            maxLines: 10,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            style: const TextStyle(fontSize: 13.5, height: 1.5),
            decoration: deco(
              'Contoh: halaman harga 3 paket, tombol biru, header dengan logo... '
              'Enter = baris baru, Shift+Enter = juga baris baru.',
            ),
          ),
          const SizedBox(height: 16),
          _sectionLabel(cs, 'GAMBAR REFERENSI / SCREENSHOT (opsional)'),
          const SizedBox(height: 8),
          _ImagesRow(
            images: _images,
            onPick: _pickImages,
            onRemove: (i) => setState(() => _images.removeAt(i)),
            picking: _picking,
          ),
          const SizedBox(height: 18),
          _sectionLabel(cs, 'TEKNOLOGI'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: kUiReplFrameworks.map((f) {
              final on = f == _framework;
              return ChoiceChip(
                label: Text(f),
                selected: on,
                showCheckmark: false,
                labelStyle: TextStyle(
                  fontSize: 12.5,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w400,
                  color: on ? cs.onPrimary : cs.onSurfaceVariant,
                ),
                selectedColor: cs.primary,
                onSelected: (_) => setState(() => _framework = f),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          _sectionLabel(cs, 'TARGET TAMPILAN'),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: kUiReplDevices.map((d) {
              final on = d == _device;
              return ChoiceChip(
                label: Text(d),
                selected: on,
                showCheckmark: false,
                labelStyle: TextStyle(
                  fontSize: 12.5,
                  fontWeight: on ? FontWeight.w700 : FontWeight.w400,
                  color: on ? cs.onPrimary : cs.onSurfaceVariant,
                ),
                selectedColor: cs.primary,
                onSelected: (_) => setState(() => _device = d),
              );
            }).toList(),
          ),
          const SizedBox(height: 14),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            dense: true,
            value: _includeJs,
            onChanged: (v) => setState(() => _includeJs = v),
            title: Text(
              'Izinkan JavaScript untuk interaksi',
              style: TextStyle(fontSize: 13.5, color: cs.onSurface),
            ),
            subtitle: Text(
              'Matikan untuk HTML + CSS statis saja.',
              style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
            ),
          ),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withOpacity(isDark ? 0.25 : 0.45),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(Icons.lightbulb_outline_rounded,
                    size: 18, color: cs.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Hasil berupa satu file HTML mandiri yang langsung bisa '
                    'dipratinjau, disalin, atau dibuka di browser.',
                    style: TextStyle(
                      fontSize: 12,
                      height: 1.35,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ),
          if (_history.isNotEmpty) ...[
            const SizedBox(height: 18),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => setState(() => _historyOpen = !_historyOpen),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(
                  children: [
                    _sectionLabel(cs, 'RIWAYAT UI REPLICATION (${_history.length})'),
                    const Spacer(),
                    Icon(
                      _historyOpen
                          ? Icons.expand_less_rounded
                          : Icons.expand_more_rounded,
                      size: 20,
                      color: cs.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
            ),
            if (_historyOpen)
              ..._history.map(
                (h) => ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: Icon(Icons.web_asset_outlined, color: cs.primary),
                  title: Text(
                    h.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13.5),
                  ),
                  subtitle: Text(
                    _fmt(h.createdAt),
                    style: TextStyle(
                      fontSize: 11.5,
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  trailing: IconButton(
                    tooltip: 'Hapus',
                    icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    onPressed: () async {
                      final list =
                          await UiReplStore.remove(h.name, h.html);
                      if (mounted) setState(() => _history = list);
                    },
                  ),
                  onTap: () {
                    _finish(
                      UiReplResult(
                        name: h.name,
                        description: '',
                        output: 'history:${h.html}',
                        framework: '',
                        device: '',
                        images: const [],
                        includeJs: false,
                      ),
                    );
                  },
                ),
              ),
          ],
        ],
      );

    final bottomBar = SafeArea(
        top: false,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 10),
          decoration: BoxDecoration(
            color: cs.surface,
            border: Border(
              top: BorderSide(color: cs.outlineVariant.withOpacity(0.35)),
            ),
          ),
          child: Row(
            children: [
              TextButton(
                onPressed: widget.embedded
                    ? widget.onExit
                    : () => Navigator.of(context).pop(),
                child: const Text('Batal'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 48,
                  child: FilledButton(
                    onPressed: _canSubmit ? _submit : null,
                    style: FilledButton.styleFrom(
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    child: const Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.web_asset_rounded, size: 18),
                        SizedBox(width: 8),
                        Text(
                          'Replikasi UI',
                          style: TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );

    final body = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        buildHeader(widget.embedded),
        if (widget.embedded)
          Divider(height: 1, color: cs.outlineVariant.withOpacity(0.35)),
        Expanded(child: content),
        bottomBar,
      ],
    );

    if (widget.embedded) {
      return Material(color: cs.surface, child: body);
    }

    return Scaffold(
      backgroundColor: cs.surface,
      appBar: AppBar(titleSpacing: 0, title: header),
      body: content,
      bottomNavigationBar: bottomBar,
    );
  }

  Widget _sectionLabel(ColorScheme cs, String s) => Text(
        s,
        style: TextStyle(
          fontSize: 11,
          letterSpacing: 0.9,
          fontWeight: FontWeight.w600,
          color: cs.onSurfaceVariant,
        ),
      );

  String _fmt(DateTime d) {
    String two(int v) => v.toString().padLeft(2, '0');
    return '${d.day}/${d.month}/${d.year} ${two(d.hour)}:${two(d.minute)}';
  }
}

class _ImagesRow extends StatelessWidget {
  const _ImagesRow({
    required this.images,
    required this.onPick,
    required this.onRemove,
    required this.picking,
  });

  final List<UiReplImage> images;
  final VoidCallback onPick;
  final ValueChanged<int> onRemove;
  final bool picking;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: 76,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: picking ? null : onPick,
              child: Container(
                width: 76,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: cs.outlineVariant.withOpacity(0.6),
                  ),
                ),
                child: picking
                    ? const Center(
                        child: SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      )
                    : Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.add_photo_alternate_outlined,
                              size: 22, color: cs.primary),
                          const SizedBox(height: 4),
                          Text(
                            'Tambah',
                            style: TextStyle(
                              fontSize: 11,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
          ...images.asMap().entries.map((e) {
            final i = e.key;
            final im = e.value;
            return Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Image.memory(
                      im.bytes,
                      width: 76,
                      height: 76,
                      fit: BoxFit.cover,
                    ),
                  ),
                  Positioned(
                    right: -6,
                    top: -6,
                    child: InkWell(
                      onTap: () => onRemove(i),
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(
                          color: cs.surface,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: cs.outlineVariant.withOpacity(0.6),
                          ),
                        ),
                        child: Icon(Icons.close_rounded,
                            size: 14, color: cs.onSurfaceVariant),
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
      ),
    );
  }
}
