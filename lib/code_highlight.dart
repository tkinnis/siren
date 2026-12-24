import 'package:highlighter/highlighter.dart' show Highlight, Mode, Node;
import 'package:highlighter/languages/all.dart' show allLanguages;

import 'lru_map.dart';

/// The syntax nodes of [code] written in [language], the info string of its
/// fence.
///
/// The language is the info string up to its first comma, without regard to
/// case, as GitHub reads it: `Dart`, `DART` and `dart,linenos` are one. Code
/// in no language, or in one Siren has no grammar for, is one plain node.
///
/// The nodes' text put together is [code], byte for byte: a leading byte
/// order mark and every carriage return stay in it, so an offset into [code]
/// is an offset into the nodes.
List<Node> highlightCode(String code, String? language) {
  final key = language?.split(',').first.trim().toLowerCase() ?? '';
  if (!_languageNames.contains(key)) return [Node(value: code)];
  final entry = (code, key);
  return _recent[entry] ??
      switch (_highlight(code, key)) {
        final nodes when code.length <= _longestKept => _recent[entry] = nodes,
        final nodes => nodes,
      };
}

/// The code highlighted last, so a block scrolled back into view is not
/// parsed again.
final _recent = LruMap<(String, String), List<Node>>(64);

/// The longest code [_recent] keeps, in characters.
const _longestKept = 64 * 1024;

final Highlight _highlighter = Highlight()
  ..registerLanguages({...allLanguages, 'ini': _keyValue, 'toml': _keyValue});

/// INI and TOML.
///
/// The package's grammar for them finds no key, because it looks for the `=`
/// after one in text that ends before it, and a line it does not know, such
/// as one that starts with a key, ends the highlighting of the whole text.
/// Here the first word of a line is its key, and any other text is plain.
final Mode _keyValue = Mode(
  case_insensitive: true,
  contains: [
    _comment(),
    Mode(className: 'section', begin: r'^\s*\[+', end: r'\]+'),
    Mode(
      className: 'attr',
      begin: r'^\s*[\w.-]+',
      starts: Mode(
        end: r'$',
        contains: [
          Mode(begin: r'\[', end: r'\]', contains: _values(nested: true)),
          ..._values(),
        ],
      ),
    ),
  ],
);

Mode _comment() => Mode(
  className: 'comment',
  variants: [
    Mode(begin: ';', end: r'$'),
    Mode(begin: '#', end: r'$'),
  ],
);

List<Mode> _values({bool nested = false}) => [
  if (nested) Mode(self: true),
  _comment(),
  Mode(className: 'literal', begin: r'\b(on|off|true|false|yes|no)\b'),
  Mode(
    className: 'string',
    contains: [Mode(begin: r'\\[\s\S]')],
    variants: [
      for (final quote in ["'''", '"""', '"', "'"])
        Mode(begin: quote, end: quote),
    ],
  ),
  Mode(className: 'number', begin: r'[+-]?\b\d[\d_]*(\.\d+)?'),
];

final Set<String> _languageNames = {
  for (final MapEntry(:key, value: mode) in allLanguages.entries) ...[
    key,
    ...?mode.aliases,
  ],
};

final Set<String> _markdownNames = {
  'markdown',
  ...?allLanguages['markdown']?.aliases,
};

List<Node> _highlight(String code, String key) {
  if (key == 'diff' || key == 'patch') return _diffNodes(code);
  if (_markdownNames.contains(key)) return _markdownNodes(code);
  return _parse(code, key);
}

List<Node> _parse(String code, String language) {
  if (code.isEmpty) return const [];
  final nodes = _highlighter.parse(code, language: language).nodes;
  return nodes == null || nodes.isEmpty ? [Node(value: code)] : nodes;
}

/// Markdown, with a leading front-matter block highlighted as the YAML or
/// TOML it is.
///
/// The block is the one GitHub's Markdown grammar reads, which is stricter
/// than the one a document opens with: it opens on a first line of exactly
/// `---` or `+++`, a byte order mark aside, and closes on the first later line
/// equal to the opener, else runs to the end.
List<Node> _markdownNodes(String code) {
  final start = code.startsWith('﻿') ? 1 : 0;
  final openerEnd = _lineEnd(code, start);
  final opener = code.substring(start, openerEnd);
  if (opener != '---' && opener != '+++') return _parse(code, 'markdown');

  var closer = code.length;
  var closerEnd = code.length;
  for (
    var newline = code.indexOf('\n', openerEnd);
    newline >= 0;
    newline = code.indexOf('\n', newline + 1)
  ) {
    final end = _lineEnd(code, newline + 1);
    if (code.substring(newline + 1, end) == opener) {
      closer = newline + 1;
      closerEnd = end;
      break;
    }
  }
  Node delimiter(int from, int to) =>
      Node(className: 'string', value: code.substring(from, to));
  return [
    if (start > 0) Node(value: code.substring(0, start)),
    delimiter(start, openerEnd),
    ..._parse(
      code.substring(openerEnd, closer),
      opener == '---' ? 'yaml' : 'toml',
    ),
    if (closer < closerEnd) delimiter(closer, closerEnd),
    ..._parse(code.substring(closerEnd), 'markdown'),
  ];
}

/// The end of the line of [code] that starts at [start], before its `\n` or
/// `\r\n`.
int _lineEnd(String code, int start) {
  final newline = code.indexOf('\n', start);
  final end = newline < 0 ? code.length : newline;
  return end > start && code.codeUnitAt(end - 1) == 0x0D ? end - 1 : end;
}

/// A diff or patch, each line by the first of GitHub's rules it matches.
List<Node> _diffNodes(String code) {
  final nodes = <Node>[];
  // Where the plain text not yet in a node starts.
  var plain = 0;
  void add(int from, int to, String className) {
    if (from > plain) nodes.add(Node(value: code.substring(plain, from)));
    nodes.add(Node(className: className, value: code.substring(from, to)));
    plain = to;
  }

  for (var start = 0; start < code.length;) {
    final end = _lineEnd(code, start);
    final line = code.substring(start, end);
    for (final (from, to, className) in _diffLine(line)) {
      add(start + from, start + to, className);
    }
    final newline = code.indexOf('\n', end);
    start = newline < 0 ? code.length : newline + 1;
  }
  if (plain < code.length) nodes.add(Node(value: code.substring(plain)));
  return nodes;
}

/// The highlighted parts of one [line] of a diff, as `(start, end, class)`;
/// the rest of it is plain.
List<(int, int, String)> _diffLine(String line) {
  // `@@ -1 +1 @@ context`: the range ends at the first closing `@@`.
  if (line.startsWith('@@')) {
    final closer = line.indexOf('@@', 3);
    return closer < 0 ? const [] : [(0, closer + 2, 'diff-range')];
  }
  // `==== //depot/a#1 - /ws/a ====`: the two files of a Perforce diff.
  if (line.startsWith('==== ')) {
    final split = line.lastIndexOf(' - ');
    if (split <= 5) return const [];
    final tail = line.substring(split);
    return [
      (0, split, 'deletion'),
      if (tail.length > 7 && tail.endsWith('===='))
        (split, line.length, 'addition'),
    ];
  }
  for (final (pattern, className) in _diffLineRules) {
    if (pattern.hasMatch(line)) return [(0, line.length, className)];
  }
  return const [];
}

/// The rules that take a whole line of a diff, tried in this order.
final List<(RegExp, String)> _diffLineRules = [
  for (final (pattern, className) in const [
    (r'^(\*{15}|={67}|-{3})$', 'diff-separator'),
    (r'^\d+(,\d+)*[adc]\d+(,\d+)*$', 'diff-range'),
    (r'^(--- .+ ----|\*\*\* .+ \*\*\*\*)$', 'diff-range'),
    (r'^diff (--git a/|-|\S+\s+\S)', 'diff-header'),
    (r'^(--- |\*\*\* ).', 'deletion'),
    (r'^\+\+\+ .', 'addition'),
    (r'^(>( |$)|\+)', 'addition'),
    (r'^!', 'diff-changed'),
    (r'^(<( |$)|-)', 'deletion'),
  ])
    (RegExp(pattern, dotAll: true), className),
];
