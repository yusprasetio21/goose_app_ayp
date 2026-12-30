/// Tema presentasi Goose Aye.
///
/// Kumpulan tema "seperti di internet" - dark neon, gradient, minimal ala
/// Swiss, editorial, glass, dll. Dipakai untuk membangun HTML dek yang
/// konsisten tapi bervariasi (cover/bagian/isi/penutup), dan ikut dibaca
/// parser untuk render native.
library;

import 'dart:math' as math;

enum PptSlideKind { cover, section, content, quote, closing }

class PptTheme {
  const PptTheme({
    required this.id,
    required this.name,
    required this.tagline,
    required this.bg,
    required this.bgAlt,
    required this.accent,
    required this.accent2,
    required this.text,
    required this.muted,
    required this.card,
    required this.display,
    required this.body,
    required this.chip,
    required this.pattern,
    this.coverLayout = 0,
    this.rounded = 20,
    this.isDark = true,
    this.uppercaseTitle = false,
    this.barWidth = 64,
  });

  final String id;
  final String name;
  final String tagline;

  /// Warna 6-digit hex TANPA '#' (kompatibel dengan PptxExporter).
  final String bg;
  final String bgAlt;
  final String accent;
  final String accent2;
  final String text;
  final String muted;
  final String card;

  /// Font untuk judul & isi (harus font yang tersedia di Windows/Android).
  final String display;
  final String body;
  final String chip;

  /// Motif latar: none | grid | dots | waves | glow | lines | rings | noise
  final String pattern;

  /// 0 = kiri (editorial), 1 = tengah (hero), 2 = split.
  final int coverLayout;
  final double rounded;

  /// Muted, subdued background (untuk slide penutup / section).
  final bool isDark;
  final bool uppercaseTitle;
  final double barWidth;

  String get _gradient =>
      'linear-gradient(135deg, #$bg 0%, #$bgAlt 55%, #$bg 100%)';
}

/// Palet tema - beragam gaya, semuanya "shareable" di internet.
const List<PptTheme> kPptThemes = [
  PptTheme(
    id: 'midnight',
    name: 'Midnight Aurora',
    tagline: 'Gelap neon · aksen aurora',
    bg: '070B18',
    bgAlt: '0E1B33',
    accent: '38BDF8',
    accent2: 'A78BFA',
    text: 'F8FAFC',
    muted: '94A3B8',
    card: '111B31',
    display: 'Segoe UI',
    body: 'Segoe UI',
    chip: '1E293B',
    pattern: 'glow',
    coverLayout: 1,
    rounded: 22,
    barWidth: 72,
  ),
  PptTheme(
    id: 'prism',
    name: 'Prism Gradient',
    tagline: 'Hero gradient, judul besar',
    bg: '1B1035',
    bgAlt: '3B1D6B',
    accent: 'F472B6',
    accent2: 'FBBF24',
    text: 'FFFFFF',
    muted: 'D8B4FE',
    card: '2A1A4D',
    display: 'Segoe UI',
    body: 'Segoe UI',
    chip: '3B1D6B',
    pattern: 'rings',
    coverLayout: 1,
    rounded: 26,
    barWidth: 96,
  ),
  PptTheme(
    id: 'paper',
    name: 'Paper Minimal',
    tagline: 'Terang, bersih, ala editorial',
    bg: 'FBFBF8',
    bgAlt: 'F1F0EA',
    accent: '0F766E',
    accent2: 'B45309',
    text: '0F172A',
    muted: '5B6472',
    card: 'FFFFFF',
    display: 'Segoe UI',
    body: 'Segoe UI',
    chip: 'E7E5DC',
    pattern: 'lines',
    coverLayout: 0,
    rounded: 10,
    isDark: false,
    barWidth: 56,
  ),
  PptTheme(
    id: 'swiss',
    name: 'Swiss Grid',
    tagline: 'Grid tegas, tipografi rapat',
    bg: 'FFFFFF',
    bgAlt: 'EDEDED',
    accent: 'E11D48',
    accent2: '111827',
    text: '111827',
    muted: '6B7280',
    card: 'F3F4F6',
    display: 'Segoe UI',
    body: 'Segoe UI',
    chip: 'E5E7EB',
    pattern: 'grid',
    coverLayout: 2,
    rounded: 4,
    isDark: false,
    uppercaseTitle: true,
    barWidth: 88,
  ),
  PptTheme(
    id: 'sunset',
    name: 'Sunset Warm',
    tagline: 'Koral keemasan, hangat',
    bg: '2B0E14',
    bgAlt: '5B1A22',
    accent: 'FB923C',
    accent2: 'FDE68A',
    text: 'FFF7ED',
    muted: 'FDBA74',
    card: '3B141B',
    display: 'Segoe UI',
    body: 'Segoe UI',
    chip: '5B1A22',
    pattern: 'waves',
    coverLayout: 1,
    rounded: 20,
    barWidth: 76,
  ),
  PptTheme(
    id: 'forest',
    name: 'Deep Forest',
    tagline: 'Hijau tenang, aksen mint',
    bg: '06110D',
    bgAlt: '0D2A1F',
    accent: '34D399',
    accent2: 'A3E635',
    text: 'ECFDF5',
    muted: '6EE7B7',
    card: '0F2A20',
    display: 'Segoe UI',
    body: 'Segoe UI',
    chip: '133A2B',
    pattern: 'dots',
    coverLayout: 0,
    rounded: 16,
    barWidth: 64,
  ),
  PptTheme(
    id: 'glass',
    name: 'Glass Frost',
    tagline: 'Kaca buram, biru dingin',
    bg: '0B1E2D',
    bgAlt: '164E63',
    accent: '67E8F9',
    accent2: 'C4B5FD',
    text: 'F0F9FF',
    muted: 'A5D8E8',
    card: '123244',
    display: 'Segoe UI',
    body: 'Segoe UI',
    chip: '164E63',
    pattern: 'noise',
    coverLayout: 1,
    rounded: 28,
    barWidth: 60,
  ),
  PptTheme(
    id: 'mono',
    name: 'Mono Terminal',
    tagline: 'Hitam-putih, monospace',
    bg: '0A0A0A',
    bgAlt: '1A1A1A',
    accent: '22C55E',
    accent2: 'E5E7EB',
    text: 'F4F4F5',
    muted: 'A1A1AA',
    card: '16161A',
    display: 'Consolas',
    body: 'Consolas',
    chip: '27272A',
    pattern: 'grid',
    coverLayout: 0,
    rounded: 6,
    barWidth: 48,
  ),
  PptTheme(
    id: 'ocean',
    name: 'Ocean Deep',
    tagline: 'Biru laut, aksen sian',
    bg: '04121F',
    bgAlt: '0A2A45',
    accent: '0EA5E9',
    accent2: '5EEAD4',
    text: 'E0F2FE',
    muted: '7DD3FC',
    card: '0C2A41',
    display: 'Segoe UI',
    body: 'Segoe UI',
    chip: '103A59',
    pattern: 'waves',
    coverLayout: 2,
    rounded: 18,
    barWidth: 70,
  ),
  PptTheme(
    id: 'blush',
    name: 'Blush Pastel',
    tagline: 'Pastel lembut, aksen ungu',
    bg: 'FFF7FB',
    bgAlt: 'FFE4F0',
    accent: 'DB2777',
    accent2: '7C3AED',
    text: '3B0A2A',
    muted: '9D5E86',
    card: 'FFFFFF',
    display: 'Segoe UI',
    body: 'Segoe UI',
    chip: 'FCE7F3',
    pattern: 'dots',
    coverLayout: 1,
    rounded: 24,
    isDark: false,
    barWidth: 80,
  ),
  PptTheme(
    id: 'ember',
    name: 'Ember Gold',
    tagline: 'Hitam pekat, emas mewah',
    bg: '0C0A09',
    bgAlt: '1C1917',
    accent: 'F5C542',
    accent2: 'D97706',
    text: 'FDF9EC',
    muted: 'C7B27A',
    card: '191512',
    display: 'Segoe UI',
    body: 'Segoe UI',
    chip: '2A241C',
    pattern: 'lines',
    coverLayout: 0,
    rounded: 12,
    barWidth: 72,
  ),
  PptTheme(
    id: 'mint',
    name: 'Fresh Mint',
    tagline: 'Hijau segar, bersih',
    bg: 'F6FEF9',
    bgAlt: 'D1FAE5',
    accent: '059669',
    accent2: '0EA5E9',
    text: '064E3B',
    muted: '4B7C6A',
    card: 'FFFFFF',
    display: 'Segoe UI',
    body: 'Segoe UI',
    chip: 'E7F9EF',
    pattern: 'glow',
    coverLayout: 2,
    rounded: 18,
    isDark: false,
    barWidth: 62,
  ),
];

PptTheme pptThemeById(String? id) {
  if (id == null || id.isEmpty) return kPptThemes.first;
  for (final t in kPptThemes) {
    if (t.id == id) return t;
  }
  return kPptThemes.first;
}

/// Pilih tema acak yang berbeda dari [currentId] (untuk tombol "Acak" &
/// agar dek tidak selalu terasa sama).
PptTheme randomPptTheme({String? currentId, math.Random? rng}) {
  final r = rng ?? math.Random();
  final pool = kPptThemes.where((t) => t.id != currentId).toList();
  if (pool.isEmpty) return kPptThemes.first;
  return pool[r.nextInt(pool.length)];
}

/// Strip semua warna -> warna mudah dibaca (kontras otomatis).
String _fgOn(String bgHex) {
  final v = int.tryParse(bgHex, radix: 16) ?? 0;
  final r = (v >> 16) & 0xFF, g = (v >> 8) & 0xFF, b = v & 0xFF;
  final lum = (0.299 * r + 0.587 * g + 0.114 * b) / 255;
  return lum > 0.62 ? '0F172A' : 'FFFFFF';
}
