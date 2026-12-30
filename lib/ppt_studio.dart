/// Studio Presentasi Goose Aye.
///
/// Satu layar untuk: pilih tema (12 tema), tulis topik, copas narasi,
/// lampirkan foto layout/contoh, pilih jumlah slide, lalu "Buat".
/// Enter = kirim, Shift+Enter = baris baru.
library;

import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import 'ppt_themes.dart';

class PptStudioResult {
  PptStudioResult({
    required this.topic,
    required this.notes,
    required this.theme,
    required this.slideCount,
    required this.images,
    this.replicateUi = false,
  });

  final String topic;
  final String notes;
  final PptTheme theme;
  final int slideCount;
  final List<PptStudioImage> images;

  /// Mode UI replication: slide mereplikasi tampilan UI dari screenshot
  /// referensi (dibuat dalam HTML oleh Goose).
  final bool replicateUi;
}

class PptStudioImage {
  PptStudioImage({required this.name, required this.bytes, required this.mime});
  final String name;
  final Uint8List bytes;
  final String mime;
}

class PptStudioPage extends StatefulWidget {
  const PptStudioPage({
    super.key,
    this.initialTopic = '',
    this.embedded = false,
    this.onExit,
    this.onResult,
  });

  final String initialTopic;

  /// True = tampil sebagai panel di dalam area konten chat (tanpa AppBar).
  final bool embedded;

  /// Dipanggil saat user menekan Batal / menutup panel (mode embedded).
  final VoidCallback? onExit;

  /// Dipanggil dengan hasil presentasi (mode embedded, alih-alih pop).
  final ValueChanged<PptStudioResult>? onResult;

  @override
  State<PptStudioPage> createState() => _PptStudioPageState();
}

class _PptStudioPageState extends State<PptStudioPage> {
  late final TextEditingController _topic;
  final TextEditingController _notes = TextEditingController();
  final FocusNode _topicFocus = FocusNode();

  late PptTheme _theme;
  int _slideCount = 10;
  bool _replicateUi = false;
  final List<PptStudioImage> _images = [];
  bool _picking = false;

  @override
  void initState() {
    super.initState();
    _topic = TextEditingController(text: widget.initialTopic);
    _theme = kPptThemes.first;
  }

  @override
  void dispose() {
    _topic.dispose();
    _notes.dispose();
    _topicFocus.dispose();
    super.dispose();
  }

  void _submit() {
    final topic = _topic.text.trim();
    if (topic.isEmpty) {
      _topicFocus.requestFocus();
      return;
    }
    _finish(
      PptStudioResult(
        topic: topic,
        notes: _notes.text.trim(),
        theme: _theme,
        slideCount: _slideCount,
        images: List<PptStudioImage>.from(_images),
        replicateUi: _replicateUi,
      ),
    );
  }

  void _finish(PptStudioResult r) {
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

  bool get _canSubmit => _topic.text.trim().isNotEmpty;

  Future<void> _pickImages() async {
    if (_picking) return;
    setState(() => _picking = true);
    try {
      // 1) Coba galeri (mobile).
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
              PptStudioImage(
                name: x.name,
                bytes: bytes,
                mime: x.mimeType ?? _mimeOf(x.name),
              ),
            );
          });
        }
        if (picked.isNotEmpty) return;
      } catch (_) {
        // Desktop: ImagePicker galeri tidak selalu tersedia -> file picker.
      }
      // 2) Pilih file gambar (desktop): file_picker 13 -> pickFiles(custom)
      // mengembalikan list PlatformFile.
      final files = await FilePicker.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['png', 'jpg', 'jpeg', 'webp', 'gif'],
      );
      for (final f in files) {
        Uint8List? bytes;
        if (f.path != null) {
          try {
            bytes = await File(f.path!).readAsBytes();
          } catch (_) {}
        }
        if (bytes == null) continue;
        if (!mounted) return;
        setState(() {
          _images.add(
            PptStudioImage(name: f.name, bytes: bytes!, mime: _mimeOf(f.name)),
          );
        });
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

    final header = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        const Text(
          'Buat Presentasi',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
        ),
        Text(
          'Pilih tema, tulis topik, lampirkan contoh layout',
          style: TextStyle(
            fontSize: 11.5,
            color: cs.onSurfaceVariant,
            fontWeight: FontWeight.w400,
          ),
        ),
      ],
    );

    final content = ListView(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
        children: [
          _sectionLabel(cs, 'TEMA'),
          const SizedBox(height: 8),
          _ThemeStrip(
            selected: _theme,
            onSelect: (t) => setState(() => _theme = t),
          ),
          const SizedBox(height: 18),
          _sectionLabel(cs, 'TOPIK'),
          const SizedBox(height: 8),
          TextField(
            controller: _topic,
            focusNode: _topicFocus,
            textInputAction: TextInputAction.done,
            onSubmitted: (_) => _submit(),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
            decoration: InputDecoration(
              hintText: 'Rencana Bisnis 2026',
              filled: true,
              fillColor: cs.surfaceContainerHighest.withOpacity(isDark ? 0.35 : 0.6),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 16),
          _sectionLabel(cs, 'NARASI / POIN (boleh copas dari mana saja)'),
          const SizedBox(height: 8),
          TextField(
            controller: _notes,
            minLines: 4,
            maxLines: 10,
            keyboardType: TextInputType.multiline,
            textInputAction: TextInputAction.newline,
            style: const TextStyle(fontSize: 13.5, height: 1.5),
            decoration: InputDecoration(
              hintText:
                  'Tempel teks, daftar poin, atau paragraf. Enter = baris baru.',
              filled: true,
              fillColor: cs.surfaceContainerHighest.withOpacity(isDark ? 0.35 : 0.6),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            ),
          ),
          const SizedBox(height: 16),
          _sectionLabel(cs, 'CONTOH LAYOUT / FOTO (opsional)'),
          const SizedBox(height: 8),
          _ImagesRow(
            images: _images,
            onPick: _pickImages,
            onRemove: (i) => setState(() => _images.removeAt(i)),
            picking: _picking,
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.fromLTRB(12, 2, 6, 2),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withOpacity(isDark ? 0.25 : 0.45),
              borderRadius: BorderRadius.circular(12),
            ),
            child: SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              dense: true,
              value: _replicateUi,
              onChanged: (v) => setState(() => _replicateUi = v),
              title: Text(
                'UI Replication',
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: cs.onSurface,
                ),
              ),
              subtitle: Text(
                'Slide mereplikasi tampilan UI dari screenshot referensi (HTML).',
                style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
              ),
            ),
          ),
          const SizedBox(height: 14),
          _sectionLabel(cs, 'JUMLAH SLIDE'),
          const SizedBox(height: 8),
          SizedBox(
            height: 38,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: const [6, 8, 10, 12, 14, 16].length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (ctx, i) {
                final n = const [6, 8, 10, 12, 14, 16][i];
                final on = n == _slideCount;
                return ChoiceChip(
                  label: Text('$n slide'),
                  selected: on,
                  showCheckmark: false,
                  labelStyle: TextStyle(
                    fontSize: 12.5,
                    fontWeight: on ? FontWeight.w700 : FontWeight.w400,
                    color: on ? cs.onPrimary : cs.onSurfaceVariant,
                  ),
                  selectedColor: cs.primary,
                  onSelected: (_) => setState(() => _slideCount = n),
                );
              },
            ),
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surfaceContainerHighest.withOpacity(isDark ? 0.25 : 0.45),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              children: [
                Icon(Icons.auto_awesome_rounded,
                    size: 18, color: cs.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'Dek akan memakai tema "${_theme.name}" dengan variasi '
                    'layout cover · isi · penutup.',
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
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: const [
                        Icon(Icons.slideshow_rounded, size: 18),
                        SizedBox(width: 8),
                        Text(
                          'Buat Presentasi',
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
        if (widget.embedded)
          Padding(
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
          ),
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
}

/// Strip tema yang bisa digeser horizontal (kartu warna + nama).
class _ThemeStrip extends StatelessWidget {
  const _ThemeStrip({required this.selected, required this.onSelect});

  final PptTheme selected;
  final ValueChanged<PptTheme> onSelect;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: 96,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: kPptThemes.length,
        separatorBuilder: (_, __) => const SizedBox(width: 10),
        itemBuilder: (ctx, i) {
          final t = kPptThemes[i];
          final on = t.id == selected.id;
          return GestureDetector(
            onTap: () => onSelect(t),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 180),
              width: 128,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                color: on
                    ? cs.primaryContainer.withOpacity(0.55)
                    : cs.surfaceContainerHighest.withOpacity(0.28),
                border: Border.all(
                  color: on ? cs.primary : cs.outlineVariant.withOpacity(0.4),
                  width: on ? 1.6 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Container(
                      width: double.infinity,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(9),
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [
                            Color(int.parse('FF${t.bg}', radix: 16)),
                            Color(int.parse('FF${t.bgAlt}', radix: 16)),
                          ],
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Container(
                        width: 28,
                        height: 5,
                        decoration: BoxDecoration(
                          color: Color(int.parse('FF${t.accent}', radix: 16)),
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 7),
                  Text(
                    t.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                      color: on ? cs.primary : cs.onSurface,
                    ),
                  ),
                  Text(
                    t.tagline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 9.5, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

class _ImagesRow extends StatelessWidget {
  const _ImagesRow({
    required this.images,
    required this.onPick,
    required this.onRemove,
    required this.picking,
  });

  final List<PptStudioImage> images;
  final VoidCallback onPick;
  final ValueChanged<int> onRemove;
  final bool picking;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SizedBox(
      height: 92,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          GestureDetector(
            onTap: picking ? null : onPick,
            child: Container(
              width: 92,
              margin: const EdgeInsets.only(right: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: cs.outlineVariant.withOpacity(0.7),
                  width: 1,
                ),
                color: cs.surfaceContainerHighest.withOpacity(0.25),
              ),
              child: Center(
                child: picking
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.add_photo_alternate_outlined,
                              size: 22, color: cs.primary),
                          const SizedBox(height: 4),
                          Text(
                            'Tambah foto',
                            style: TextStyle(
                              fontSize: 10.5,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
              ),
            ),
          ),
          for (var i = 0; i < images.length; i++)
            Stack(
              children: [
                Container(
                  width: 92,
                  height: 92,
                  margin: const EdgeInsets.only(right: 10),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(12),
                    image: DecorationImage(
                      image: MemoryImage(images[i].bytes),
                      fit: BoxFit.cover,
                    ),
                  ),
                ),
                Positioned(
                  right: 4,
                  top: 4,
                  child: GestureDetector(
                    onTap: () => onRemove(i),
                    child: Container(
                      decoration: const BoxDecoration(
                        color: Colors.black54,
                        shape: BoxShape.circle,
                      ),
                      padding: const EdgeInsets.all(3),
                      child: const Icon(
                        Icons.close,
                        size: 13,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ),
              ],
            ),
        ],
      ),
    );
  }
}
