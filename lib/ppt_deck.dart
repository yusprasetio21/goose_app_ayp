/// Fitur Presentasi (PPT) Goose Aye — render & export TANPA VM/Python.
///
/// Alur:
/// 1. Goose membalas dengan SATU blok ```html berisi dek slide:
///    <!-- goose-aye:deck title="Judul" -->
///    <section class="slide" data-bg="#0B1220" data-accent="#38BDF8">
///      <h1>Judul slide</h1>
///      <ul><li>Poin</li></ul>
///    </section>
/// 2. Aplikasi mem-parsing HTML tersebut (PptDeckParser) dan merendernya
///    secara native (SlideDeckPage) — geser kiri/kanan antar slide.
/// 3. Export .pptx murni di Dart (PptxExporter): membangun OOXML +
///    zip via package:archive, lalu dibagikan via share sheet (bisa
///    di-upload ke Google Drive / dibuka di Google Slides).
library;

import 'dart:io' show File, Platform;
import 'dart:typed_data' show Uint8List;

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'mermaid_viewer.dart' show HtmlPreviewPage;
import 'ppt_html.dart' show deckHtmlThemeId;
import 'ppt_themes.dart';

const String _kDefaultBg = '0B1220';
const String _kDefaultAccent = '38BDF8';

/// Palet aksen untuk slide tanpa warna eksplisit (bervariasi per slide).
const List<String> _kAccentPalette = [
  '38BDF8',
  '34D399',
  'F59E0B',
  'F472B6',
  'A78BFA',
  '22D3EE',
];

// ---------------------------------------------------------------------------
// Model
// ---------------------------------------------------------------------------

class PptSlide {
  PptSlide({
    required this.title,
    this.subtitle,
    List<String> bullets = const [],
    this.bg,
    this.accent,
    this.kind = PptSlideKind.content,
  }) : bullets = List<String>.unmodifiable(bullets);

  final String title;
  final String? subtitle;
  final List<String> bullets;
  final String? bg; // hex tanpa '#'
  final String? accent;
  final PptSlideKind kind;
}

class PptDeck {
  PptDeck({
    required this.title,
    required this.slides,
    required this.source,
    this.themeId,
  });

  final String title;
  final List<PptSlide> slides;
  final String source; // HTML asli (untuk tampilan web view)
  final String? themeId;

  PptTheme get theme => pptThemeById(themeId);
}

// ---------------------------------------------------------------------------
// Parser HTML dek
// ---------------------------------------------------------------------------

class PptDeckParser {
  PptDeckParser._();

  static final _markerRe = RegExp(
    "<!--\\s*goose-aye:deck[^>]*?title\\s*=\\s*[\"']([^\"']*)[\"']",
    caseSensitive: false,
  );

  static final _sectionRe = RegExp(
    "<(section|article|div)\\b[^>]*class\\s*=\\s*[\"']"
    "[^\"']*\\bslide\\b[^\"']*[\"'][^>]*>([\\s\\S]*?)</\\1>",
    caseSensitive: false,
  );

  static final _tagRe = RegExp(r'<[^>]+>');
  static final _bgStyleRe = RegExp(
    r'background(?:-color)?\s*:\s*(?:#\s*)?([0-9a-fA-F]{3,8})',
    caseSensitive: false,
  );

  /// true bila potongan kode tampak seperti dek slide.
  static bool looksLikeDeck(String code) {
    if (code.length > 200000) return false;
    if (_markerRe.hasMatch(code)) return true;
    return _sectionRe.allMatches(code).length >= 2;
  }

  /// Parse HTML dek; return null bila tidak ditemukan slide.
  static PptDeck? parse(String source) {
    if (!looksLikeDeck(source)) return null;
    final matches = _sectionRe.allMatches(source).toList();
    if (matches.isEmpty) return null;

    var deckTitle = (_markerRe.firstMatch(source)?.group(1) ?? '').trim();
    if (deckTitle.isEmpty) {
      deckTitle = _stripTags(
        RegExp(
              r'<title[^>]*>([\s\S]*?)</title>',
              caseSensitive: false,
            ).firstMatch(source)?.group(1) ??
            '',
      );
    }
    if (deckTitle.isEmpty) deckTitle = 'Presentasi';

    final slides = <PptSlide>[];
    for (final m in matches) {
      final full = m.group(0) ?? '';
      final gt = full.indexOf('>');
      final openTag = gt >= 0 ? full.substring(0, gt + 1) : full;
      final body = m.group(2) ?? '';

      final title = _stripTags(
        _firstGroup(body, r'<h1[^>]*>([\s\S]*?)</h1>') ??
            _firstGroup(body, r'<h2[^>]*>([\s\S]*?)</h2>') ??
            _firstGroup(body, r'<h3[^>]*>([\s\S]*?)</h3>') ??
            '',
      );

      final bullets = RegExp(r'<li[^>]*>([\s\S]*?)</li>', caseSensitive: false)
          .allMatches(body)
          .map((e) => _stripTags(e.group(1) ?? ''))
          .where((t) => t.isNotEmpty)
          .take(14)
          .toList();

      final paragraphs = RegExp(r'<p[^>]*>([\s\S]*?)</p>', caseSensitive: false)
          .allMatches(body)
          .map((e) => _stripTags(e.group(1) ?? ''))
          .where((t) => t.isNotEmpty && t != title)
          .toList();

      String? subtitle;
      if (bullets.isEmpty) {
        subtitle = paragraphs.isNotEmpty ? paragraphs.first : null;
      } else {
        // Paragraf pembuka sebelum list pertama dianggap subjudul.
        final ulIdx = body.toLowerCase().indexOf('<ul');
        final pIdx = RegExp(
          r'<p[^>]*>[\s\S]*?</p>',
          caseSensitive: false,
        ).firstMatch(body);
        if (pIdx != null && ulIdx >= 0 && pIdx.end <= ulIdx) {
          subtitle = paragraphs.isNotEmpty ? paragraphs.first : null;
        }
      }

      final bg =
          _attr(openTag, 'data-bg') ?? _bgStyleRe.firstMatch(openTag)?.group(1);
      final accent = _attr(openTag, 'data-accent');
      final kindRaw = (_attr(openTag, 'data-kind') ?? '').toLowerCase();

      slides.add(
        PptSlide(
          title: title,
          subtitle: subtitle,
          bullets: bullets,
          bg: _cleanHex(bg),
          accent: _cleanHex(accent),
          kind: _kindOf(kindRaw, title),
        ),
      );
    }

    if (slides.isEmpty) return null;
    if (slides.first.title.isEmpty && deckTitle != 'Presentasi') {
      slides[0] = PptSlide(
        title: deckTitle,
        subtitle: slides.first.subtitle,
        bullets: slides.first.bullets,
        bg: slides.first.bg,
        accent: slides.first.accent,
        kind: slides.first.kind,
      );
    }
    return PptDeck(
      title: deckTitle,
      slides: slides,
      source: source,
      themeId: deckHtmlThemeId(source),
    );
  }

  /// Tentukan jenis slide dari data-kind; fallback heuristik dari judul.
  static PptSlideKind _kindOf(String raw, String title) {
    switch (raw) {
      case 'cover':
        return PptSlideKind.cover;
      case 'section':
        return PptSlideKind.section;
      case 'quote':
        return PptSlideKind.quote;
      case 'closing':
        return PptSlideKind.closing;
      case 'content':
        return PptSlideKind.content;
    }
    final t = title.toLowerCase();
    if (t.startsWith('terima kasih') || t == 'thank you' || t == 'thanks') {
      return PptSlideKind.closing;
    }
    return PptSlideKind.content;
  }

  static String? _firstGroup(String src, String pattern) =>
      RegExp(pattern, caseSensitive: false).firstMatch(src)?.group(1);

  static String? _attr(String tag, String name) {
    final m = RegExp(
      '$name\\s*=\\s*["\']([^"\']*)["\']',
      caseSensitive: false,
    ).firstMatch(tag);
    return m?.group(1);
  }

  static String? _cleanHex(String? raw) {
    if (raw == null) return null;
    var h = raw.replaceAll('#', '').trim();
    if (h.length == 3) {
      h = h.split('').map((c) => '$c$c').join();
    }
    if (h.length >= 6) h = h.substring(0, 6);
    return h.length == 6 ? h.toUpperCase() : null;
  }

  static String _stripTags(String s) {
    var t = s.replaceAll(_tagRe, ' ');
    const ents = {
      '&nbsp;': ' ',
      '&amp;': '&',
      '&lt;': '<',
      '&gt;': '>',
      '&quot;': '"',
      '&#39;': "'",
      '&apos;': "'",
      '&rsquo;': '’',
      '&mdash;': '—',
      '&ndash;': '–',
      '&hellip;': '…',
    };
    ents.forEach((k, v) => t = t.replaceAll(k, v));
    return t.replaceAll(RegExp(r'\s+'), ' ').trim();
  }
}

// ---------------------------------------------------------------------------
// Exporter .pptx (OOXML murni Dart, tanpa VM/Python)
// ---------------------------------------------------------------------------

class PptxExporter {
  PptxExporter._();

  static const int _cx = 12192000; // 16:9 (13.33 in)
  static const int _cy = 6858000;

  static Uint8List export(PptDeck deck) {
    final arch = Archive();
    void add(String path, String content) =>
        arch.addFile(ArchiveFile.string(path, content));

    final now = DateTime.now().toUtc().toIso8601String();
    final slides = deck.slides.isEmpty
        ? [PptSlide(title: deck.title)]
        : deck.slides;

    // [Content_Types].xml
    final ct = StringBuffer()
      ..write(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
        '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
        '<Default Extension="xml" ContentType="application/xml"/>'
        '<Override PartName="/ppt/presentation.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.presentation.main+xml"/>'
        '<Override PartName="/ppt/slideMasters/slideMaster1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideMaster+xml"/>'
        '<Override PartName="/ppt/slideLayouts/slideLayout1.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slideLayout+xml"/>'
        '<Override PartName="/ppt/theme/theme1.xml" ContentType="application/vnd.openxmlformats-officedocument.theme+xml"/>'
        '<Override PartName="/docProps/core.xml" ContentType="application/vnd.openxmlformats-package.core-properties+xml"/>'
        '<Override PartName="/docProps/app.xml" ContentType="application/vnd.openxmlformats-officedocument.extended-properties+xml"/>',
      );
    for (var i = 1; i <= slides.length; i++) {
      ct.write(
        '<Override PartName="/ppt/slides/slide$i.xml" ContentType="application/vnd.openxmlformats-officedocument.presentationml.slide+xml"/>',
      );
    }
    ct.write('</Types>');
    add('[Content_Types].xml', ct.toString());

    add(
      '_rels/.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="ppt/presentation.xml"/>'
          '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/package/2006/relationships/metadata/core-properties" Target="docProps/core.xml"/>'
          '<Relationship Id="rId3" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/extended-properties" Target="docProps/app.xml"/>'
          '</Relationships>',
    );

    add(
      'docProps/core.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
          '<cp:coreProperties xmlns:cp="http://schemas.openxmlformats.org/package/2006/metadata/core-properties" '
          'xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:dcterms="http://purl.org/dc/terms/" '
          'xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">'
          '<dc:title>${_esc(deck.title)}</dc:title>'
          '<dc:creator>Goose Aye</dc:creator>'
          '<cp:lastModifiedBy>Goose Aye</cp:lastModifiedBy>'
          '<dcterms:created xsi:type="dcterms:W3CDTF">$now</dcterms:created>'
          '<dcterms:modified xsi:type="dcterms:W3CDTF">$now</dcterms:modified>'
          '</cp:coreProperties>',
    );

    add(
      'docProps/app.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
          '<Properties xmlns="http://schemas.openxmlformats.org/officeDocument/2006/extended-properties">'
          '<Application>Goose Aye</Application>'
          '<PresentationFormat>Custom</PresentationFormat>'
          '<Slides>${slides.length}</Slides>'
          '</Properties>',
    );

    // presentation.xml
    final sldIds = StringBuffer();
    for (var i = 0; i < slides.length; i++) {
      sldIds.write('<p:sldId id="${256 + i}" r:id="rId${2 + i}"/>');
    }
    add(
      'ppt/presentation.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
          '<p:presentation xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
          'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" saveSubsetFonts="1">'
          '<p:sldMasterIdLst><p:sldMasterId id="2147483648" r:id="rId1"/></p:sldMasterIdLst>'
          '<p:sldIdLst>$sldIds</p:sldIdLst>'
          '<p:sldSz cx="$_cx" cy="$_cy"/>'
          '<p:notesSz cx="6858000" cy="9144000"/>'
          '</p:presentation>',
    );

    final rels = StringBuffer()
      ..write(
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
        '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="slideMasters/slideMaster1.xml"/>',
      );
    for (var i = 0; i < slides.length; i++) {
      rels.write(
        '<Relationship Id="rId${2 + i}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slide" Target="slides/slide${i + 1}.xml"/>',
      );
    }
    rels.write(
      '<Relationship Id="rId${2 + slides.length}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="theme/theme1.xml"/>'
      '</Relationships>',
    );
    add('ppt/_rels/presentation.xml.rels', rels.toString());

    add(
      'ppt/slideMasters/slideMaster1.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
          '<p:sldMaster xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
          'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">'
          '<p:cSld><p:spTree>'
          '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
          '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/>'
          '<a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>'
          '</p:spTree></p:cSld>'
          '<p:clrMap bg1="lt1" tx1="dk1" bg2="lt2" tx2="dk2" accent1="accent1" accent2="accent2" '
          'accent3="accent3" accent4="accent4" accent5="accent5" accent6="accent6" hlink="hlink" folHlink="folHlink"/>'
          '<p:sldLayoutIdLst><p:sldLayoutId id="2147483649" r:id="rId1"/></p:sldLayoutIdLst>'
          '</p:sldMaster>',
    );

    add(
      'ppt/slideMasters/_rels/slideMaster1.xml.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>'
          '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/theme" Target="../theme/theme1.xml"/>'
          '</Relationships>',
    );

    add(
      'ppt/slideLayouts/slideLayout1.xml',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
          '<p:sldLayout xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
          'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
          'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main" type="blank" preserve="1">'
          '<p:cSld name="Blank"><p:spTree>'
          '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
          '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/>'
          '<a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>'
          '</p:spTree></p:cSld>'
          '<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>'
          '</p:sldLayout>',
    );

    add(
      'ppt/slideLayouts/_rels/slideLayout1.xml.rels',
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
          '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
          '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideMaster" Target="../slideMasters/slideMaster1.xml"/>'
          '</Relationships>',
    );

    add('ppt/theme/theme1.xml', _themeXml());

    for (var i = 0; i < slides.length; i++) {
      add('ppt/slides/slide${i + 1}.xml', _slideXml(slides[i], i));
      add(
        'ppt/slides/_rels/slide${i + 1}.xml.rels',
        '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
            '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
            '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/slideLayout" Target="../slideLayouts/slideLayout1.xml"/>'
            '</Relationships>',
      );
    }

    final bytes = ZipEncoder().encode(arch);
    if (bytes == null) throw StateError('Gagal membuat zip pptx');
    return Uint8List.fromList(bytes);
  }

  static String _slideXml(PptSlide s, int index) {
    final bg = s.bg ?? _kDefaultBg;
    final accent = s.accent ?? _kAccentPalette[index % _kAccentPalette.length];
    final light = _isLight(bg);
    final titleColor = light ? '0F172A' : 'FFFFFF';
    final bodyColor = light ? '1E293B' : 'E2E8F0';
    final muted = light ? '475569' : '94A3B8';

    final body = StringBuffer();
    if ((s.subtitle ?? '').isNotEmpty) {
      body.write(
        '<a:p><a:pPr><a:spcBef><a:spcPts val="100"/></a:spcBef></a:pPr>'
        '<a:r><a:rPr lang="id-ID" sz="1500" b="0" dirty="0">'
        '<a:solidFill><a:srgbClr val="$muted"/></a:solidFill></a:rPr>'
        '<a:t>${_esc(s.subtitle!)}</a:t></a:r></a:p>',
      );
    }
    for (var i = 0; i < s.bullets.length; i++) {
      body.write(
        '<a:p><a:pPr marL="285750" indent="-285750">'
        '<a:spcBef><a:spcPts val="${i == 0 && body.isEmpty ? 600 : 1000}"/></a:spcBef>'
        '<a:buClr><a:srgbClr val="$accent"/></a:buClr>'
        '<a:buSzPct val="90000"/>'
        '<a:buFont typeface="Arial" pitchFamily="34" charset="0"/>'
        '<a:buChar char="•"/></a:pPr>'
        '<a:r><a:rPr lang="id-ID" sz="2000" dirty="0">'
        '<a:solidFill><a:srgbClr val="$bodyColor"/></a:solidFill></a:rPr>'
        '<a:t>${_esc(s.bullets[i])}</a:t></a:r></a:p>',
      );
    }

    return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
        '<p:sld xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" '
        'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships" '
        'xmlns:p="http://schemas.openxmlformats.org/presentationml/2006/main">'
        '<p:cSld>'
        '<p:bg><p:bgPr><a:solidFill><a:srgbClr val="$bg"/></a:solidFill>'
        '<a:effectLst/></p:bgPr></p:bg>'
        '<p:spTree>'
        '<p:nvGrpSpPr><p:cNvPr id="1" name=""/><p:cNvGrpSpPr/><p:nvPr/></p:nvGrpSpPr>'
        '<p:grpSpPr><a:xfrm><a:off x="0" y="0"/><a:ext cx="0" cy="0"/>'
        '<a:chOff x="0" y="0"/><a:chExt cx="0" cy="0"/></a:xfrm></p:grpSpPr>'
        // Accent bar
        '<p:sp><p:nvSpPr><p:cNvPr id="2" name="AccentBar"/><p:cNvSpPr/><p:nvPr/></p:nvSpPr>'
        '<p:spPr><a:xfrm><a:off x="838200" y="603500"/><a:ext cx="1143000" cy="68580"/></a:xfrm>'
        '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom>'
        '<a:solidFill><a:srgbClr val="$accent"/></a:solidFill><a:ln><a:noFill/></a:ln></p:spPr>'
        '<p:txBody><a:bodyPr/><a:lstStyle/><a:p><a:endParaRPr lang="id-ID"/></a:p></p:txBody></p:sp>'
        // Title
        '<p:sp><p:nvSpPr><p:cNvPr id="3" name="Title"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr/></p:nvSpPr>'
        '<p:spPr><a:xfrm><a:off x="838200" y="731520"/><a:ext cx="10515600" cy="1257300"/></a:xfrm>'
        '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/></p:spPr>'
        '<p:txBody><a:bodyPr wrap="square" rtlCol="0" anchor="t"/><a:lstStyle/>'
        '<a:p><a:r><a:rPr lang="id-ID" sz="3600" b="1" dirty="0">'
        '<a:solidFill><a:srgbClr val="$titleColor"/></a:solidFill></a:rPr>'
        '<a:t>${_esc(s.title)}</a:t></a:r></a:p>'
        '</p:txBody></p:sp>'
        // Body
        '<p:sp><p:nvSpPr><p:cNvPr id="4" name="Content"/><p:cNvSpPr><a:spLocks noGrp="1"/></p:cNvSpPr><p:nvPr/></p:nvSpPr>'
        '<p:spPr><a:xfrm><a:off x="838200" y="2286000"/><a:ext cx="10515600" cy="4191000"/></a:xfrm>'
        '<a:prstGeom prst="rect"><a:avLst/></a:prstGeom><a:noFill/></p:spPr>'
        '<p:txBody><a:bodyPr wrap="square" rtlCol="0" anchor="t"><a:normAutofit/></a:bodyPr><a:lstStyle/>'
        '$body</p:txBody></p:sp>'
        '</p:spTree></p:cSld>'
        '<p:clrMapOvr><a:masterClrMapping/></p:clrMapOvr>'
        '</p:sld>';
  }

  static String _themeXml() =>
      '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n'
      '<a:theme xmlns:a="http://schemas.openxmlformats.org/drawingml/2006/main" name="GooseAye">'
      '<a:themeElements>'
      '<a:clrScheme name="GooseAye">'
      '<a:dk1><a:srgbClr val="000000"/></a:dk1><a:lt1><a:srgbClr val="FFFFFF"/></a:lt1>'
      '<a:dk2><a:srgbClr val="0B1220"/></a:dk2><a:lt2><a:srgbClr val="F1F5F9"/></a:lt2>'
      '<a:accent1><a:srgbClr val="38BDF8"/></a:accent1>'
      '<a:accent2><a:srgbClr val="34D399"/></a:accent2>'
      '<a:accent3><a:srgbClr val="F59E0B"/></a:accent3>'
      '<a:accent4><a:srgbClr val="F472B6"/></a:accent4>'
      '<a:accent5><a:srgbClr val="A78BFA"/></a:accent5>'
      '<a:accent6><a:srgbClr val="22D3EE"/></a:accent6>'
      '<a:hlink><a:srgbClr val="38BDF8"/></a:hlink>'
      '<a:folHlink><a:srgbClr val="A78BFA"/></a:folHlink>'
      '</a:clrScheme>'
      '<a:fontScheme name="GooseAye">'
      '<a:majorFont><a:latin typeface="Calibri Light"/><a:ea typeface=""/><a:cs typeface=""/></a:majorFont>'
      '<a:minorFont><a:latin typeface="Calibri"/><a:ea typeface=""/><a:cs typeface=""/></a:minorFont>'
      '</a:fontScheme>'
      '<a:fmtScheme name="GooseAye">'
      '<a:fillStyleLst>'
      '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'
      '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'
      '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'
      '</a:fillStyleLst>'
      '<a:lnStyleLst>'
      '<a:ln w="6350"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln>'
      '<a:ln w="12700"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln>'
      '<a:ln w="19050"><a:solidFill><a:schemeClr val="phClr"/></a:solidFill></a:ln>'
      '</a:lnStyleLst>'
      '<a:effectStyleLst>'
      '<a:effectStyle><a:effectLst/></a:effectStyle>'
      '<a:effectStyle><a:effectLst/></a:effectStyle>'
      '<a:effectStyle><a:effectLst/></a:effectStyle>'
      '</a:effectStyleLst>'
      '<a:bgFillStyleLst>'
      '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'
      '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'
      '<a:solidFill><a:schemeClr val="phClr"/></a:solidFill>'
      '</a:bgFillStyleLst>'
      '</a:fmtScheme>'
      '</a:themeElements>'
      '<a:objectDefaults/><a:extraClrSchemeLst/>'
      '</a:theme>';

  static bool _isLight(String hex) {
    final v = int.tryParse(hex, radix: 16) ?? 0x0B1220;
    final r = (v >> 16) & 0xFF;
    final g = (v >> 8) & 0xFF;
    final b = v & 0xFF;
    return (0.299 * r + 0.587 * g + 0.114 * b) > 150;
  }

  static String _esc(String s) => s
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;');
}

// ---------------------------------------------------------------------------
// Helper export + share
// ---------------------------------------------------------------------------

String _safeFileName(String title) {
  var s = title.replaceAll(RegExp(r'[\\/:*?"<>|#%]+'), ' ').trim();
  s = s.replaceAll(RegExp(r'\s+'), '-');
  if (s.isEmpty) s = 'Presentasi';
  if (s.length > 60) s = s.substring(0, 60);
  return s;
}

Color deckColor(String? hex, {required bool accent}) {
  final fallback = accent ? _kDefaultAccent : _kDefaultBg;
  final h = (hex ?? '').replaceAll('#', '');
  final v = int.tryParse(h, radix: 16);
  if (v == null) return Color(0xFF000000 + (int.parse(fallback, radix: 16)));
  return Color(0xFF000000 + (v & 0xFFFFFF));
}

Future<void> exportAndSharePptx(BuildContext context, PptDeck deck) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    final bytes = PptxExporter.export(deck);
    final dir = await getTemporaryDirectory();
    final name = _safeFileName(deck.title);
    final file = File('${dir.path}${Platform.pathSeparator}$name.pptx');
    await file.writeAsBytes(bytes, flush: true);
    await SharePlus.instance.share(
      ShareParams(
        files: [
          XFile(
            file.path,
            mimeType:
                'application/vnd.openxmlformats-officedocument.presentationml.presentation',
          ),
        ],
        text: deck.title,
      ),
    );
  } catch (e) {
    messenger?.showSnackBar(SnackBar(content: Text('Gagal export .pptx: $e')));
  }
}

Future<void> openGoogleSlides(BuildContext context) async {
  final messenger = ScaffoldMessenger.maybeOf(context);
  try {
    await launchUrl(
      Uri.parse('https://docs.google.com/presentation/u/0/'),
      mode: LaunchMode.externalApplication,
    );
  } catch (_) {}
  messenger?.showSnackBar(
    const SnackBar(
      content: Text(
        'Di Google Slides: File → Import slides → Upload → pilih file .pptx hasil export.',
      ),
      duration: Duration(seconds: 6),
    ),
  );
}

// ---------------------------------------------------------------------------
// Kartu deck di chat
// ---------------------------------------------------------------------------

class PptDeckCard extends StatelessWidget {
  const PptDeckCard({super.key, required this.code, this.isStreaming = false});

  final String code;
  final bool isStreaming;

  @override
  Widget build(BuildContext context) {
    final deck = PptDeckParser.parse(code);
    final cs = Theme.of(context).colorScheme;
    final icon = Container(
      width: 40,
      height: 40,
      decoration: BoxDecoration(
        color: cs.primary.withOpacity(0.14),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Icon(Icons.slideshow_rounded, color: cs.primary, size: 22),
    );
    final trailing = deck == null
        ? null
        : Icon(Icons.chevron_right_rounded, color: cs.onSurfaceVariant);

    late final String title;
    late final String subtitle;
    if (deck == null) {
      title = isStreaming ? 'Menyusun slide…' : 'Slide deck (HTML)';
      subtitle = isStreaming
          ? 'Presentasi sedang dibuat'
          : 'Format dek belum dikenali — ketuk untuk lihat HTML';
    } else {
      title = deck.title;
      subtitle = isStreaming
          ? 'Menyusun slide… (${deck.slides.length} slide)'
          : '${deck.slides.length} slide • ketuk untuk presentasi & export PPT';
    }

    return Card(
      margin: const EdgeInsets.symmetric(vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          if (deck != null) {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => SlideDeckPage(deck: deck)),
            );
          } else if (!isStreaming) {
            Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => HtmlPreviewPage(html: code)),
            );
          }
        },
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              icon,
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 14.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12.5,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Lihat kode HTML',
                visualDensity: VisualDensity.compact,
                icon: Icon(
                  Icons.code_rounded,
                  size: 18,
                  color: cs.onSurfaceVariant,
                ),
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => HtmlPreviewPage(html: code),
                  ),
                ),
              ),
              if (trailing != null) trailing,
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Viewer slide full-screen (native, geser antar slide)
// ---------------------------------------------------------------------------

class SlideDeckPage extends StatefulWidget {
  const SlideDeckPage({super.key, required this.deck});

  final PptDeck deck;

  @override
  State<SlideDeckPage> createState() => _SlideDeckPageState();
}

class _SlideDeckPageState extends State<SlideDeckPage> {
  final PageController _controller = PageController();
  double _page = 0;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _controller.addListener(() {
      final p = _controller.page;
      if (p != null && p != _page) setState(() => _page = p);
    });
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  bool get _mobile => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

  Future<void> _export() async {
    setState(() => _exporting = true);
    await exportAndSharePptx(context, widget.deck);
    if (mounted) setState(() => _exporting = false);
  }

  @override
  Widget build(BuildContext context) {
    final n = widget.deck.slides.length;
    final idx = _page.round().clamp(0, n - 1);
    return Scaffold(
      backgroundColor: const Color(0xFF05080F),
      appBar: AppBar(
        title: Text(
          widget.deck.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            tooltip: 'Lihat HTML asli',
            icon: const Icon(Icons.code_rounded),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => HtmlPreviewPage(html: widget.deck.source),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Google Slides',
            icon: const Icon(Icons.open_in_new_rounded),
            onPressed: () => openGoogleSlides(context),
          ),
          IconButton(
            tooltip: 'Export .pptx',
            icon: _exporting
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.ios_share_rounded),
            onPressed: _exporting ? null : _export,
          ),
        ],
      ),
      body: PageView.builder(
        controller: _controller,
        itemCount: n,
        itemBuilder: (context, i) => _SlideView(
          slide: widget.deck.slides[i],
          index: i,
          theme: widget.deck.theme,
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton.icon(
                onPressed: idx > 0
                    ? () => _controller.previousPage(
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeOut,
                      )
                    : null,
                icon: const Icon(Icons.chevron_left_rounded),
                label: const Text('Sebelumnya'),
              ),
              Text(
                '${idx + 1} / $n',
                style: TextStyle(color: Colors.white.withOpacity(0.75)),
              ),
              TextButton.icon(
                onPressed: idx < n - 1
                    ? () => _controller.nextPage(
                        duration: const Duration(milliseconds: 250),
                        curve: Curves.easeOut,
                      )
                    : null,
                icon: const Icon(Icons.chevron_right_rounded),
                label: const Text('Berikutnya'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SlideView extends StatelessWidget {
  const _SlideView({
    required this.slide,
    required this.index,
    this.theme,
  });

  final PptSlide slide;
  final int index;
  final PptTheme? theme;

  @override
  Widget build(BuildContext context) {
    final th = theme ?? kPptThemes.first;
    final bg = deckColor(slide.bg ?? th.bg, accent: false);
    final accent = deckColor(
      slide.accent ?? th.accent,
      accent: true,
    );
    final accent2 = deckColor(th.accent2, accent: true);
    final light = bg.computeLuminance() > 0.55;
    final titleColor = light ? const Color(0xFF0F172A) : Colors.white;
    final bodyColor = light ? const Color(0xFF1E293B) : const Color(0xFFE2E8F0);
    final muted = light ? const Color(0xFF475569) : const Color(0xFF94A3B8);
    final bgAlt = deckColor(th.bgAlt, accent: false);
    final titleSize = switch (slide.kind) {
      PptSlideKind.cover => slide.title.length > 40 ? 30.0 : 38.0,
      PptSlideKind.closing => 34.0,
      PptSlideKind.section => 32.0,
      PptSlideKind.quote => 26.0,
      PptSlideKind.content => slide.title.length > 60 ? 22.0 : 27.0,
    };

    final centered = slide.kind == PptSlideKind.cover ||
        slide.kind == PptSlideKind.closing;

    final body = Column(
      crossAxisAlignment:
          centered ? CrossAxisAlignment.center : CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (!centered)
          Container(
            width: th.barWidth,
            height: 5,
            decoration: BoxDecoration(
              color: accent,
              borderRadius: BorderRadius.circular(3),
            ),
          ),
        if (!centered) const SizedBox(height: 18),
        if (slide.title.isNotEmpty)
          Text(
            th.uppercaseTitle ? slide.title.toUpperCase() : slide.title,
            textAlign: centered ? TextAlign.center : TextAlign.start,
            style: TextStyle(
              fontSize: titleSize,
              height: 1.18,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.3,
              color: slide.kind == PptSlideKind.section ? accent : titleColor,
            ),
          ),
        if ((slide.subtitle ?? '').isNotEmpty) ...[
          const SizedBox(height: 12),
          Text(
            slide.subtitle!,
            textAlign: centered ? TextAlign.center : TextAlign.start,
            style: TextStyle(fontSize: 16.5, height: 1.5, color: muted),
          ),
        ],
        if (slide.bullets.isNotEmpty) ...[
          const SizedBox(height: 22),
          Expanded(
            child: ListView.builder(
              padding: EdgeInsets.zero,
              itemCount: slide.bullets.length,
              itemBuilder: (context, i) => Padding(
                padding: const EdgeInsets.only(bottom: 15),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 9,
                      height: 9,
                      margin: const EdgeInsets.only(top: 8),
                      decoration: BoxDecoration(
                        color: i.isEven ? accent : accent2,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        slide.bullets[i],
                        style: TextStyle(
                          fontSize: 18.5,
                          height: 1.45,
                          color: bodyColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [bg, bgAlt, bg],
        ),
      ),
      child: Stack(
        children: [
          // Motif latar sesuai tema.
          Positioned.fill(child: _pattern(th, accent, accent2)),
          Positioned(
            right: -90,
            top: -90,
            child: Container(
              width: 260,
              height: 260,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accent.withOpacity(0.13),
              ),
            ),
          ),
          Positioned(
            left: -70,
            bottom: -80,
            child: Container(
              width: 200,
              height: 200,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: accent2.withOpacity(0.09),
              ),
            ),
          ),
          Padding(
            padding: EdgeInsets.fromLTRB(
              centered ? 44 : 34,
              centered ? 40 : 44,
              centered ? 44 : 34,
              30,
            ),
            child: Column(
              children: [
                Expanded(
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 980),
                      child: body,
                    ),
                  ),
                ),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: (light ? Colors.black : Colors.white)
                            .withOpacity(0.07),
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: (light ? Colors.black : Colors.white)
                              .withOpacity(0.16),
                        ),
                      ),
                      child: Text(
                        '${index + 1}',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: muted,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Container(
                      width: 26,
                      height: 3,
                      decoration: BoxDecoration(
                        color: accent.withOpacity(0.85),
                        borderRadius: BorderRadius.circular(2),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// Motif latar (grid / dots / lines) digambar dengan CustomPaint tipis.
  Widget _pattern(PptTheme th, Color accent, Color accent2) {
    switch (th.pattern) {
      case 'grid':
        return CustomPaint(painter: _DotGridPainter(color: accent.withOpacity(0.10), step: 44, radius: 1.1));
      case 'dots':
        return CustomPaint(painter: _DotGridPainter(color: accent.withOpacity(0.16), step: 34, radius: 2.0));
      case 'lines':
        return CustomPaint(painter: _LinePatternPainter(color: accent.withOpacity(0.10), step: 26));
      case 'waves':
        return CustomPaint(painter: _LinePatternPainter(color: accent2.withOpacity(0.12), step: 18, slanted: true));
      case 'rings':
        return CustomPaint(painter: _RingPatternPainter(color: accent.withOpacity(0.10)));
      case 'glow':
      case 'noise':
      default:
        return const SizedBox.shrink();
    }
  }
}

class _DotGridPainter extends CustomPainter {
  _DotGridPainter({required this.color, required this.step, required this.radius});
  final Color color;
  final double step;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..color = color;
    for (double y = step / 2; y < size.height; y += step) {
      for (double x = step / 2; x < size.width; x += step) {
        canvas.drawCircle(Offset(x, y), radius, p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DotGridPainter old) => old.color != color;
}

class _LinePatternPainter extends CustomPainter {
  _LinePatternPainter({required this.color, required this.step, this.slanted = false});
  final Color color;
  final double step;
  final bool slanted;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 1;
    if (!slanted) {
      for (double y = step / 2; y < size.height; y += step) {
        canvas.drawLine(Offset(0, y), Offset(size.width, y), p);
      }
    } else {
      for (double x = -size.height; x < size.width; x += step) {
        canvas.drawLine(Offset(x, size.height), Offset(x + size.height, 0), p);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _LinePatternPainter old) => old.color != color;
}

class _RingPatternPainter extends CustomPainter {
  _RingPatternPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final c = size.center(Offset.zero);
    for (double r = 80; r < size.longestSide; r += 70) {
      canvas.drawCircle(c, r, p);
    }
  }

  @override
  bool shouldRepaint(covariant _RingPatternPainter old) => old.color != color;
}
