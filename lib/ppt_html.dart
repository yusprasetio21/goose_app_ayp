/// Pembangun HTML presentasi Goose Aye.
///
/// Menghasilkan satu file HTML mandiri (tanpa CDN) yang:
///  - memakai tema dari [PptTheme] (12 tema, 8 motif latar),
///  - menyusun variasi layout (cover / section / isi / kutipan / penutup),
///  - bisa digeser (keyboard, tombol, klik),
///  - dipakai oleh PptDeckParser untuk render native & export .pptx.
library;

import 'dart:convert';

import 'ppt_themes.dart';

class PptInputSlide {
  PptInputSlide({
    required this.title,
    this.subtitle,
    this.bullets = const [],
    this.kind = PptSlideKind.content,
  });

  final String title;
  final String? subtitle;
  final List<String> bullets;
  final PptSlideKind kind;
}

class PptOutline {
  PptOutline(this.topic, this.slides, this.theme);

  final String topic;
  final List<PptInputSlide> slides;
  final PptTheme theme;
}

class PptOutlineBuilder {
  PptOutlineBuilder._();

  /// Bangun outline dari topik + teks/narasi user (boleh hasil copy-paste).
  /// Bila narasi cukup panjang, pecah per baris/paragraf menjadi slide.
  static PptOutline fromInput({
    required String topic,
    required PptTheme theme,
    String notes = '',
    List<String> extraBullets = const [],
  }) {
    final t = topic.trim().isEmpty ? 'Presentasi' : topic.trim();
    final lines = notes
        .split(RegExp(r'\r?\n'))
        .map((e) => e.replaceAll(RegExp(r'^\s*[-*•\d.)]+\s*'), '').trim())
        .where((e) => e.isNotEmpty)
        .toList();

    // Kelompokkan narasi: paragraf pendek -> satu slide, paragraf panjang
    // dipecah 4 poin per slide.
    final slides = <PptInputSlide>[];
    slides.add(
      PptInputSlide(
        title: t,
        subtitle: 'Presentasi · ${theme.name}',
        kind: PptSlideKind.cover,
      ),
    );

    final allPoints = <String>[...extraBullets, ...lines];
    if (allPoints.isNotEmpty) {
      const per = 4;
      for (var i = 0; i < allPoints.length; i += per) {
        final chunk = allPoints.sublist(
          i,
          (i + per).clamp(0, allPoints.length),
        );
        slides.add(
          PptInputSlide(
            title: i == 0 ? 'Ringkasan' : 'Bagian ${(i ~/ per) + 1}',
            bullets: chunk,
          ),
        );
      }
    } else {
      slides.add(
        PptInputSlide(
          title: 'Latar Belakang',
          bullets: const [
            'Masalah yang ingin diselesaikan',
            'Peluang yang terlihat',
            'Kenapa sekarang',
          ],
        ),
      );
      slides.add(
        PptInputSlide(
          title: 'Solusi',
          bullets: const [
            'Pendekatan utama',
            'Keunggulan',
            'Diferensiasi',
          ],
        ),
      );
      slides.add(
        PptInputSlide(
          title: 'Rencana',
          bullets: const ['Langkah 1', 'Langkah 2', 'Langkah 3'],
        ),
      );
    }

    slides.add(
      PptInputSlide(
        title: 'Terima Kasih',
        subtitle: 'Pertanyaan & diskusi',
        kind: PptSlideKind.closing,
      ),
    );
    return PptOutline(t, slides, theme);
  }
}

/// Bangun HTML dek dari outline. Semua CSS di-inline agar tidak butuh CDN.
String buildDeckHtml(PptOutline outline) {
  final t = outline.theme;
  final b = StringBuffer();
  final esc = _esc;

  b.writeln('<!-- goose-aye:deck title="${esc(outline.topic)}" '
      'theme="${t.id}" -->');
  b.writeln('<!DOCTYPE html>');
  b.writeln('<html lang="id">');
  b.writeln('<head>');
  b.writeln('<meta charset="utf-8">');
  b.writeln('<meta name="viewport" content="width=device-width,initial-scale=1">');
  b.writeln('<title>${esc(outline.topic)}</title>');
  b.writeln('<style>${_baseCss(t)}</style>');
  b.writeln('</head>');
  b.writeln('<body>');
  b.writeln('<main class="deck">');

  final n = outline.slides.length;
  for (var i = 0; i < n; i++) {
    final s = outline.slides[i];
    final kind = s.kind.name;
    final bulletHtml = s.bullets.isEmpty
        ? ''
        : '<ul class="points">${s.bullets.map((x) => '<li>${esc(x)}</li>').join()}</ul>';
    final sub = (s.subtitle ?? '').trim().isEmpty
        ? ''
        : '<p class="sub">${esc(s.subtitle!)}</p>';
    final chip = '<span class="chip">${i + 1} / $n</span>';
    b.writeln(
      '<section class="slide kind-$kind" data-kind="$kind" '
      'data-bg="#${t.bg}" data-accent="#${t.accent}">'
      '<div class="bar"></div>'
      '<div class="body">'
      '<h1>${esc(s.title)}</h1>'
      '$sub$bulletHtml'
      '</div>$chip'
      '</section>',
    );
  }

  b.writeln('</main>');
  b.writeln('<script>${_deckJs()}</script>');
  b.writeln('</body>');
  b.writeln('</html>');
  return b.toString();
}

String _esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String _baseCss(PptTheme t) {
  final bgGradient =
      'linear-gradient(135deg,#${t.bg} 0%,#${t.bgAlt} 58%,#${t.bg} 100%)';
  final fg = t.text;
  final muted = t.muted;
  return '''
*{box-sizing:border-box;margin:0;padding:0}
html,body{height:100%;background:#${t.bg};color:#$fg;font-family:'${t.body}',system-ui,-apple-system,'Segoe UI',sans-serif}
body{display:flex;align-items:center;justify-content:center;overflow:hidden}
.deck{position:relative;width:100vw;height:100vh}
.slide{position:absolute;inset:0;display:flex;flex-direction:column;justify-content:center;
  padding:clamp(28px,6vw,84px);opacity:0;transform:translateX(40px);transition:opacity .35s ease,transform .35s ease;
  background:$bgGradient;overflow:hidden;pointer-events:none}
.slide.active{opacity:1;transform:none;pointer-events:auto}
.slide::before,.slide::after{content:'';position:absolute;border-radius:50%;filter:blur(60px);opacity:.35}
.slide::before{width:42vw;height:42vw;right:-12vw;top:-18vw;background:#${t.accent}}
.slide::after{width:30vw;height:30vw;left:-10vw;bottom:-16vw;background:#${t.accent2};opacity:.18}
.slide .bar{position:absolute;left:0;top:0;width:6px;height:100%;background:linear-gradient(#${t.accent},#${t.accent2})}
.slide .body{position:relative;z-index:2;max-width:1120px}
h1{font-family:'${t.display}',system-ui,'Segoe UI',sans-serif;font-weight:800;line-height:1.1;
  font-size:clamp(30px,5.6vw,68px);letter-spacing:${t.uppercaseTitle ? '0.01em' : '-0.02em'};
  ${t.uppercaseTitle ? 'text-transform:uppercase;' : ''}}
.sub{margin-top:16px;font-size:clamp(15px,1.9vw,24px);color:#$muted;line-height:1.45;max-width:72ch}
.points{margin-top:30px;list-style:none;display:grid;gap:14px;max-width:90ch}
.points li{position:relative;padding-left:34px;font-size:clamp(14px,1.7vw,22px);line-height:1.5;color:#$fg}
.points li::before{content:'';position:absolute;left:2px;top:.62em;width:10px;height:10px;border-radius:50%;
  background:#${t.accent};box-shadow:0 0 0 5px rgba(255,255,255,.06)}
.chip{position:absolute;right:clamp(20px,3vw,44px);bottom:clamp(18px,2.6vw,34px);font-size:clamp(11px,1.1vw,14px);
  letter-spacing:.08em;color:#$muted;border:1px solid rgba(255,255,255,.16);padding:6px 12px;border-radius:999px;
  background:rgba(0,0,0,.22)}
.kind-cover .body{max-width:1000px}
.kind-cover h1{font-size:clamp(36px,7vw,84px)}
.kind-closing h1{font-size:clamp(34px,6.4vw,74px)}
.kind-section h1{font-size:clamp(28px,5vw,56px);color:#${t.accent}}
.kind-quote h1{font-weight:600;font-style:italic;font-size:clamp(22px,3.6vw,42px);line-height:1.35}
''';
}

String _deckJs() => r'''
(function(){
  var slides=Array.prototype.slice.call(document.querySelectorAll('.slide'));
  var i=0;
  function show(n){ i=Math.max(0,Math.min(slides.length-1,n));
    slides.forEach(function(s,k){ s.classList.toggle('active',k===i); }); }
  document.addEventListener('keydown',function(e){
    if(e.key==='ArrowRight'||e.key==='PageDown'||e.key===' ') show(i+1);
    if(e.key==='ArrowLeft'||e.key==='PageUp') show(i-1);
    if(e.key==='Home') show(0); if(e.key==='End') show(slides.length-1);
  });
  document.addEventListener('click',function(e){ if(e.clientX>window.innerWidth*0.72) show(i+1); });
  show(0);
})();
''';

/// Regex penanda tema pada komentar goose-aye:deck.
final RegExp _deckThemeRe = RegExp(
  r'''goose-aye:deck[^>]*theme\s*=\s*["']([a-z0-9_-]+)''',
  caseSensitive: false,
);

/// Uji cepat: apakah HTML berisi penanda tema Goose Aye.
bool deckHtmlHasTheme(String html) => _deckThemeRe.hasMatch(html);

/// Ambil id tema dari HTML (null bila tidak ada).
String? deckHtmlThemeId(String html) =>
    _deckThemeRe.firstMatch(html)?.group(1);

/// Ubah JSON hasil encode untuk debug (tidak dipakai runtime).
String encodeOutlineDebug(PptOutline o) => jsonEncode({
  'topic': o.topic,
  'theme': o.theme.id,
  'slides': o.slides
      .map((s) => {'title': s.title, 'sub': s.subtitle, 'kind': s.kind.name})
      .toList(),
});
