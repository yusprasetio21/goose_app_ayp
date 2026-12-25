import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Syntax highlight ala VS Code (tema Dark+) untuk blok kode markdown.
/// Tokenizer regex sederhana: komentar, string, angka, keyword, tipe, fungsi.
/// Warna mengikuti VS Code Dark+: keyword biru, control purple, string oranye,
/// komentar hijau, tipe teal, fungsi kuning, variabel biru muda.
class VscCodeBlock extends StatelessWidget {
  const VscCodeBlock({super.key, required this.code, this.language = ''});

  final String code;
  final String language;

  // Palet VS Code Dark+
  static const _bg = Color(0xFF1E1E1E);
  static const _headerBg = Color(0xFF252526);
  static const _border = Color(0xFF2D2D2D);
  static const _muted = Color(0xFF858585);
  static const _default = Color(0xFFD4D4D4);
  static const _comment = Color(0xFF6A9955);
  static const _string = Color(0xFFCE9178);
  static const _number = Color(0xFFB5CEA8);
  static const _keyword = Color(0xFF569CD6);
  static const _control = Color(0xFFC586C0);
  static const _type = Color(0xFF4EC9B0);
  static const _function = Color(0xFFDCDCAA);
  static const _variable = Color(0xFF9CDCFE);

  static const _keywords = {
    'abstract',
    'as',
    'assert',
    'async',
    'await',
    'base',
    'bool',
    'byte',
    'char',
    'class',
    'const',
    'covariant',
    'data',
    'def',
    'default',
    'deferred',
    'double',
    'dynamic',
    'enum',
    'event',
    'export',
    'extends',
    'extension',
    'external',
    'factory',
    'false',
    'final',
    'finally',
    'float',
    'func',
    'function',
    'fun',
    'get',
    'global',
    'impl',
    'implements',
    'import',
    'instanceof',
    'int',
    'interface',
    'internal',
    'is',
    'lambda',
    'late',
    'let',
    'library',
    'long',
    'mixin',
    'namespace',
    'native',
    'new',
    'nil',
    'none',
    'null',
    'object',
    'operator',
    'override',
    'package',
    'private',
    'protected',
    'public',
    'readonly',
    'record',
    'ref',
    'require',
    'required',
    'rethrow',
    'sealed',
    'self',
    'set',
    'short',
    'signed',
    'sizeof',
    'static',
    'string',
    'struct',
    'super',
    'synchronized',
    'template',
    'this',
    'throw',
    'throws',
    'trait',
    'transient',
    'true',
    'try',
    'type',
    'typedef',
    'typeof',
    'union',
    'unsigned',
    'use',
    'using',
    'val',
    'var',
    'virtual',
    'void',
    'volatile',
    'when',
    'where',
    'with',
  };

  static const _controls = {
    'if',
    'else',
    'for',
    'while',
    'do',
    'switch',
    'case',
    'break',
    'continue',
    'return',
    'catch',
    'except',
    'finally',
    'raise',
    'yield',
    'from',
    'as',
    'in',
    'of',
    'and',
    'or',
    'not',
    'pass',
    'then',
    'elif',
    'endif',
    'loop',
    'match',
    'guard',
    'defer',
    'select',
    'await',
  };

  static final _tokenRe = RegExp(
    r'(?<comment>//[^\n]*|#[^\n]*|/\*[\s\S]*?\*/|<!--[\s\S]*?-->)'
    r'|(?<str>"""[\s\S]*?"""|'
    r"'''[\s\S]*?'''|"
    r'r?"(?:\\.|[^"\\\n])*"|r?'
    r"'(?:\\.|[^'\\\n])*'|"
    r'`(?:\\.|[^`\\])*`)'
    r'|(?<num>\b\d[\d_]*(?:\.\d+)?(?:[eE][+-]?\d+)?\b)'
    r'|(?<word>[A-Za-z_$][A-Za-z0-9_$]*)',
    multiLine: true,
  );

  static bool _nextIsParen(String s, int from) {
    for (var i = from; i < s.length; i++) {
      final c = s[i];
      if (c.trim().isEmpty) continue;
      return c == '(';
    }
    return false;
  }

  static List<TextSpan> highlightSpans(String code) {
    final spans = <TextSpan>[];
    var last = 0;
    for (final m in _tokenRe.allMatches(code)) {
      if (m.start > last) {
        spans.add(TextSpan(text: code.substring(last, m.start)));
      }
      final word = m.namedGroup('word');
      Color color;
      if (m.namedGroup('comment') != null) {
        color = _comment;
      } else if (m.namedGroup('str') != null) {
        color = _string;
      } else if (m.namedGroup('num') != null) {
        color = _number;
      } else if (word != null) {
        if (_controls.contains(word)) {
          color = _control;
        } else if (_keywords.contains(word)) {
          color = _keyword;
        } else if (_nextIsParen(code, m.end)) {
          color = _function;
        } else if (word.isNotEmpty && word[0].toUpperCase() == word[0]) {
          color = _type;
        } else {
          color = _variable;
        }
      } else {
        color = _default;
      }
      spans.add(
        TextSpan(
          text: m[0],
          style: TextStyle(color: color),
        ),
      );
      last = m.end;
    }
    if (last < code.length) {
      spans.add(TextSpan(text: code.substring(last)));
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final lang = language.trim().toLowerCase();
    return Container(
      margin: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        color: _bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: _border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(12, 5, 6, 5),
            decoration: const BoxDecoration(
              color: _headerBg,
              borderRadius: BorderRadius.only(
                topLeft: Radius.circular(10),
                topRight: Radius.circular(10),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    lang.isEmpty ? 'code' : lang,
                    style: const TextStyle(
                      color: _muted,
                      fontSize: 10.5,
                      fontFamily: 'monospace',
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(6),
                  onTap: () async {
                    await Clipboard.setData(ClipboardData(text: code));
                  },
                  child: const Padding(
                    padding: EdgeInsets.all(4),
                    child: Icon(
                      Icons.content_copy_rounded,
                      size: 13,
                      color: _muted,
                    ),
                  ),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
            scrollDirection: Axis.horizontal,
            child: SelectableText.rich(
              TextSpan(
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 13,
                  height: 1.6,
                  color: _default,
                ),
                children: highlightSpans(code),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Panel "Proses berpikir" bergaya editor VS Code (Dark+):
/// gutter nomor baris, teks berwarna, rapih per baris & kolom.
class VscThinkingText extends StatelessWidget {
  const VscThinkingText({super.key, required this.text});

  final String text;

  static final _bulletRe = RegExp(r'^(\s*)([-*â€¢]|\d+\.)\s');

  @override
  Widget build(BuildContext context) {
    var lines = text.replaceAll('\r\n', '\n').split('\n');
    // Streaming panjang: tampilkan 300 baris terakhir agar tetap ringan.
    final start = lines.length > 300 ? lines.length - 300 : 0;
    if (start > 0) lines = lines.sublist(start);
    final gutter = lines.length.toString().length * 7.5 + 14;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 10),
      decoration: BoxDecoration(
        color: VscCodeBlock._bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: VscCodeBlock._border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < lines.length; i++)
            _row(lines[i], start + i + 1, gutter),
        ],
      ),
    );
  }

  Widget _row(String line, int no, double gutter) {
    const base = TextStyle(
      fontFamily: 'monospace',
      fontSize: 12.5,
      height: 1.55,
      color: VscCodeBlock._default,
    );
    InlineSpan content;
    final trimmed = line.trim();
    if (trimmed.isEmpty) {
      content = const TextSpan(text: ' ');
    } else if (trimmed.startsWith('#')) {
      content = TextSpan(
        text: line,
        style: const TextStyle(
          color: VscCodeBlock._keyword,
          fontWeight: FontWeight.w700,
        ),
      );
    } else if (trimmed.startsWith('>')) {
      content = TextSpan(
        text: line,
        style: const TextStyle(
          color: VscCodeBlock._comment,
          fontStyle: FontStyle.italic,
        ),
      );
    } else {
      final bullet = _bulletRe.firstMatch(line);
      if (bullet != null) {
        content = TextSpan(
          children: [
            TextSpan(
              text: line.substring(0, bullet.end),
              style: const TextStyle(color: VscCodeBlock._function),
            ),
            ...VscCodeBlock.highlightSpans(line.substring(bullet.end)),
          ],
        );
      } else {
        content = TextSpan(children: VscCodeBlock.highlightSpans(line));
      }
    }
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 0.5),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: gutter,
            child: Text(
              '$no',
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 10.5,
                height: 1.55,
                color: VscCodeBlock._muted,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: SelectableText.rich(
              TextSpan(style: base, children: [content]),
            ),
          ),
        ],
      ),
    );
  }
}
