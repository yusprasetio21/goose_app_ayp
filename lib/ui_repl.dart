/// Fitur "UI Replication": ubah screenshot / deskripsi UI menjadi HTML
/// mandiri (tailwind-free, CSS inline) yang bisa dipratinjau di aplikasi,
/// disalin, atau dibuka di browser.
///
/// Alur:
/// 1. Goose membalas blok ```html biasa (tanpa marker goose-aye:deck).
/// 2. Kartu _HtmlPreviewCard di chat menampilkan "Preview Web / HTML"
///    yang bisa diketuk untuk dibuka penuh (mobile: WebView, desktop:
///    tampilan kode + tombol Kembali).
library;

import 'dart:typed_data';

import 'ui_repl_store.dart' show UiReplHistoryItem;

class UiReplResult {
  UiReplResult({
    required this.name,
    required this.description,
    required this.output,
    required this.framework,
    required this.device,
    required this.images,
    required this.includeJs,
  });

  final String name;
  final String description;
  final String output;
  final String framework;
  final String device;
  final List<UiReplImage> images;
  final bool includeJs;
}

class UiReplImage {
  UiReplImage({required this.name, required this.bytes, required this.mime});
  final String name;
  final Uint8List bytes;
  final String mime;
}

const List<String> kUiReplFrameworks = [
  'HTML + CSS (tanpa framework)',
  'Tailwind CSS (CDN)',
  'Bootstrap 5 (CDN)',
];

const List<String> kUiReplDevices = [
  'Responsive (mobile + desktop)',
  'Mobile (390px)',
  'Desktop (1440px)',
  'Tablet (768px)',
];

/// Prompt yang dikirim ke Goose untuk menghasilkan replikasi UI.
String uiReplicationPrompt({
  required String name,
  required String description,
  required String framework,
  required String device,
  required int imageCount,
  required bool includeJs,
}) {
  final b = StringBuffer();
  b.writeln(
    'TUGAS: buat replikasi UI (UI replication) untuk "${name.trim().isEmpty ? 'desain' : name.trim()}".',
  );
  if (description.trim().isNotEmpty) {
    b.writeln('Deskripsi / kebutuhan:');
    b.writeln(description.trim());
  }
  if (imageCount > 0) {
    b.writeln(
      'Ada $imageCount gambar referensi (screenshot / mockup) yang dilampirkan. '
      'Tiru tata letak, hierarki, jarak, warna, tipografi, dan komponennya '
      'sedekat mungkin dengan referensi.',
    );
  }
  b.writeln(
    'Target tampilan: $device. Teknologi: $framework. '
    '${includeJs ? 'Boleh pakai JavaScript vanilla untuk interaksi.' : 'Cukup HTML + CSS statis.'}',
  );
  b.writeln(
    'WAJIB: balas HANYA satu blok kode ```html berisi SATU file HTML lengkap '
    'yang mandiri (CSS di dalam <style>, tidak butuh build tool), '
    'responsif, rapi, dan bisa langsung dibuka di browser. '
    'Gunakan font sistem (system-ui, Segoe UI, Roboto), ikon SVG inline '
    '(bukan font icon), gambar placeholder via https://placehold.co atau '
    'data-uri SVG. Jangan buat file di VM, jangan pakai Python - '
    'aplikasi Goose Aye akan menampilkan hasilnya sebagai Preview HTML.',
  );
  return b.toString();
}

/// Ringkasan singkat dari HTML untuk riwayat (judul + info).
UiReplHistoryItem uiReplHistoryItem({
  required String name,
  required String html,
}) {
  final title = RegExp(
    r'<title[^>]*>([\s\S]*?)</title>',
    caseSensitive: false,
  ).firstMatch(html)?.group(1)?.trim();
  final h1 = RegExp(
    r'<h1[^>]*>([\s\S]*?)</h1>',
    caseSensitive: false,
  ).firstMatch(html)?.group(1)?.trim();
  return UiReplHistoryItem(
    name: name.trim().isEmpty ? (title ?? h1 ?? 'UI Replication') : name.trim(),
    html: html,
    createdAt: DateTime.now(),
  );
}
