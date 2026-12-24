import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:highlighter/highlighter.dart' show Mode, Node;
import 'package:highlighter/languages/all.dart' show allLanguages;
import 'package:siren/code_highlight.dart';
import 'package:siren/code_palette.dart';
import 'package:siren/theme.dart';

import 'support/siren_harness.dart';

const _bom = '﻿';

/// The text of [nodes] put together.
String _textOf(List<Node> nodes) =>
    [for (final node in nodes) node.value ?? _textOf(node.children ?? const [])]
        .join();

/// The runs of text [code] draws in, each with its role; text next to text in
/// the same role is one run.
List<(String, CodeRole)> _runs(String code, String? language) {
  final out = <(String, CodeRole)>[];
  void visit(Node node, CodeRole inherited) {
    final own = roleOfClass[node.className] ?? CodeRole.plain;
    final role = own == CodeRole.plain ? inherited : own;
    if (node.value case final String text when text.isNotEmpty) {
      if (out.isNotEmpty && out.last.$2 == role) {
        out.last = (out.last.$1 + text, role);
      } else {
        out.add((text, role));
      }
    }
    for (final child in node.children ?? const <Node>[]) {
      visit(child, role);
    }
  }

  for (final node in highlightCode(code, language)) {
    visit(node, CodeRole.plain);
  }
  return out;
}

/// The role of the first run that holds [text].
CodeRole _roleOf(String text, String code, String language) => _runs(
  code,
  language,
).firstWhere((run) => run.$1.contains(text), orElse: () => fail(text)).$2;

/// The recorded lines of a diff, each with the runs GitHub draws it in.
final Map<String, List<(String, CodeRole)>> _diffLines = {
  for (final (role, lines) in <(CodeRole, List<String>)>[
    (CodeRole.diffSeparator, ['*' * 15, '=' * 67, '---']),
    (
      CodeRole.plain,
      [
        '=' * 66,
        '*' * 14,
        '==== //depot/a#1',
        'Index: x',
        'Only in a: b',
        r'\ No newline at end of file',
        'plain context',
      ],
    ),
    (
      CodeRole.diffDeleted,
      [
        '----',
        '--- a/x.txt',
        '*** a/x.txt',
        '- deleted',
        '-deleted',
        '< deleted',
        '<',
      ],
    ),
    (
      CodeRole.diffRange,
      [
        '5c5',
        '1,3d2',
        '12a13,15',
        '@@ -1,2 +1,3 @@',
        '*** 1,3 ****',
        '--- 1,3 ----',
        '--- x ----',
      ],
    ),
    (
      CodeRole.diffHeader,
      ['diff --git a/x.txt b/x.txt', 'diff -u a b', 'diff -r a b', 'diff - b'],
    ),
    (
      CodeRole.diffInserted,
      ['+++ b/x.txt', '+ inserted', '+inserted', '> inserted', '>'],
    ),
    (CodeRole.diffChanged, ['! changed', '!c']),
  ])
    for (final line in lines) line: [(line, role)],
  '@@ -1 +1 @@ def main():': [
    ('@@ -1 +1 @@', CodeRole.diffRange),
    (' def main():', CodeRole.plain),
  ],
  '@@@ -1,2 -1,2 +1,3 @@@': [
    ('@@@ -1,2 -1,2 +1,3 @@', CodeRole.diffRange),
    ('@', CodeRole.plain),
  ],
  '@@@ -1 -1 +1 @@@ ctx': [
    ('@@@ -1 -1 +1 @@', CodeRole.diffRange),
    ('@ ctx', CodeRole.plain),
  ],
  '==== //depot/a#1 - /ws/a ====': [
    ('==== //depot/a#1', CodeRole.diffDeleted),
    (' - /ws/a ====', CodeRole.diffInserted),
  ],
  '==== //depot/a#1 - /ws/a': [
    ('==== //depot/a#1', CodeRole.diffDeleted),
    (' - /ws/a', CodeRole.plain),
  ],
  '==== a - b ====': [
    ('==== a', CodeRole.diffDeleted),
    (' - b ====', CodeRole.diffInserted),
  ],
};

void main() {
  // Reddens when a class a grammar gives has no role: its text then draws in
  // the colour of the code around it by accident.
  test('every class the grammars give has a role', () {
    final languages = <String>{
      for (final MapEntry(:key, :value) in allLanguages.entries) ...[
        key,
        ...?value.aliases,
      ],
    };
    final unmapped = <String, Set<String>>{};
    final seen = <Mode>{};
    void visit(String language, Mode? mode) {
      if (mode == null || !seen.add(mode)) return;
      void check(String? className) {
        if (className == null ||
            className.isEmpty ||
            roleOfClass.containsKey(className) ||
            languages.contains(className)) {
          return;
        }
        (unmapped[className] ??= {}).add(language);
      }

      check(mode.className);
      if (mode.keywords case final Map<dynamic, dynamic> keywords) {
        keywords.keys.cast<String>().forEach(check);
      } else if (mode.keywords != null || mode.beginKeywords != null) {
        check('keyword');
      }
      for (final inner in [
        ...?mode.contains,
        ...?mode.variants,
        mode.starts,
        ...?mode.refs?.values,
      ]) {
        visit(language, inner);
      }
    }

    allLanguages.forEach(visit);
    expect(seen.length, greaterThan(1000));
    expect(unmapped, isEmpty);
  });

  for (final brightness in Brightness.values) {
    // Reddens when a role has no style or one that cannot be read on the
    // code background, when a diff line's fill hides the selection under it,
    // or when a role changes the font the view draws code in.
    test('every role reads on the ${brightness.name} code background', () {
      final appTheme = brightness == Brightness.dark
          ? SirenTheme.dark
          : SirenTheme.light;
      final background = appTheme.extension<SirenColors>()!.codeBlockBg!;
      final styles = codeRoleStyles(brightness);
      expect(styles.keys, unorderedEquals(CodeRole.values));
      for (final MapEntry(key: role, value: style) in styles.entries) {
        final fill = style.backgroundColor ?? background;
        expect(
          contrastOn(style.color!, fill, background),
          greaterThanOrEqualTo(4.5),
          reason: '$role',
        );
        expect(style.backgroundColor?.a ?? 0, lessThan(1), reason: '$role');
        expect(
          (
            style.fontFamily,
            style.fontSize,
            style.letterSpacing,
            style.wordSpacing,
          ),
          (null, null, null, null),
          reason: '$role',
        );
      }
      final theme = highlightTheme(brightness);
      expect(theme['root'], styles[CodeRole.plain]);
      for (final MapEntry(key: className, value: role) in roleOfClass.entries) {
        expect(
          theme[className],
          role == CodeRole.plain ? isNull : styles[role],
          reason: className,
        );
      }
    });
  }

  group('the text of highlighted code is the code', () {
    void expectExact(String code, String language) =>
        expect(_textOf(highlightCode(code, language)), code, reason: language);

    // Reddens when highlighting drops a byte order mark or a carriage return:
    // every find match after it would then be painted in the wrong place.
    test('with a byte order mark and carriage returns', () {
      const frontMatter = '---\ntitle: "A"\n---\n\n# H\n\n- x\n';
      final diff = '${_diffLines.keys.join('\n')}\n';
      for (final (language, code) in [
        ('markdown', frontMatter),
        ('markdown', frontMatter.replaceAll('---', '+++')),
        ('markdown', '---\nno closer'),
        ('markdown', '---'),
        ('markdown', ''),
        ('yaml', 'a: 1\n'),
        ('toml', 'a = 1\n'),
        ('diff', diff),
        ('diff', '+a\n\n+b'),
        ('unknown', 'plain\n'),
      ]) {
        for (final text in [code, code.replaceAll('\n', '\r\n')]) {
          expectExact(text, language);
          expectExact('$_bom$text', language);
        }
      }
    });

    // Reddens when a grammar loses text of the code blocks in Siren's own
    // documents.
    test('in every fence of the documents', () {
      final fence = RegExp(
        r'^( *)(`{3,}|~{3,})([^\n`]*)\n(.*?)^\1\2',
        multiLine: true,
        dotAll: true,
      );
      var count = 0;
      for (final file in [
        File('README.md'),
        ...Directory('docs').listSync().whereType<File>(),
      ]) {
        if (!file.path.endsWith('.md')) continue;
        for (final match in fence.allMatches(file.readAsStringSync())) {
          expectExact(match[4]!, match[3]!.trim());
          count++;
        }
      }
      expect(count, greaterThan(20));
    });
  });

  group('a diff', () {
    // Reddens when a rule is dropped or tried out of order: a separator of
    // three equals signs, a range that ends at the last `@`, a change that
    // needs a space after `!`, or a file name that starts after ` - `.
    for (final MapEntry(key: line, value: runs) in _diffLines.entries) {
      test('draws `$line` as GitHub does', () {
        expect(_runs(line, 'diff'), runs);
        // Beside other lines, and with a carriage return, it is the same.
        expect(_runs('x\r\n$line\r\nx', 'diff'), [
          if (runs.first.$2 == CodeRole.plain)
            ('x\r\n$line\r\nx', CodeRole.plain)
          else ...[
            ('x\r\n', CodeRole.plain),
            ...runs.take(runs.length - 1),
            if (runs.last.$2 == CodeRole.plain)
              ('${runs.last.$1}\r\nx', CodeRole.plain)
            else ...[
              runs.last,
              ('\r\nx', CodeRole.plain),
            ],
          ],
        ]);
      });
    }
  });

  // Reddens when a line the grammar does not know ends the highlighting, when
  // a key is not found, or when an array ends at its first line.
  test('INI and TOML keep their colours past any line', () {
    const code = '[t]\n? odd\na = [\n  "x",\n  true,\n]\nb = 2 # note\n';
    for (final language in ['ini', 'toml']) {
      for (final (text, role) in [
        ('[t]', CodeRole.section),
        ('? odd', CodeRole.plain),
        ('a', CodeRole.attribute),
        ('"x"', CodeRole.string),
        ('true', CodeRole.literal),
        ('b', CodeRole.attribute),
        ('2', CodeRole.number),
        ('# note', CodeRole.comment),
      ]) {
        expect(_roleOf(text, code, language), role, reason: '$language $text');
      }
    }
  });

  group('front matter in Markdown source', () {
    void expectClosed(String source, String key) {
      expect(_roleOf(key, source, 'markdown'), CodeRole.attribute);
      expect(_roleOf('# H', source, 'markdown'), CodeRole.section);
    }

    void expectNone(String source) => expect(
      _runs(source, 'markdown').map((run) => run.$2),
      isNot(contains(CodeRole.attribute)),
      reason: source,
    );

    // Reddens when the block is highlighted as Markdown, or its delimiters
    // as a rule.
    test('is highlighted as YAML or TOML', () {
      const yaml = '---\ntitle: "A"\nn: 3\nb: true\n# note\n---\n\n# H\n';
      expectClosed(yaml, 'title');
      expect(_runs(yaml, 'markdown').first, ('---', CodeRole.string));
      expect(_roleOf('"A"', yaml, 'markdown'), CodeRole.string);
      expect(_roleOf('3', yaml, 'markdown'), CodeRole.number);
      expect(_roleOf('true', yaml, 'markdown'), CodeRole.literal);
      expect(_roleOf('# note', yaml, 'markdown'), CodeRole.comment);

      const toml = '+++\ntitle = "A"\nn = 3\n# note\n+++\n\n# H\n';
      expectClosed(toml, 'title');
      expect(_runs(toml, 'markdown').first, ('+++', CodeRole.string));
      expect(_roleOf('"A"', toml, 'markdown'), CodeRole.string);
      expect(_roleOf('# note', toml, 'markdown'), CodeRole.comment);
    });

    // Reddens when a byte order mark or carriage returns hide the block, or
    // when a blank line inside it ends it.
    test('opens after a byte order mark and with any line ending', () {
      expectClosed('$_bom---\na: 1\n---\n# H\n', 'a');
      expectClosed('---\r\na: 1\r\n---\r\n# H\r\n', 'a');
      expectClosed('---\n\na: 1\n---\n# H\n', 'a');
    });

    // Reddens when a line that only looks like a delimiter opens the block.
    test('opens on a first line of three dashes or pluses alone', () {
      for (final opener in ['---   ', ' ---', '----', '--- x', '\n---']) {
        expectNone('$opener\na: 1\n---\n# H\n');
      }
    });

    // Reddens when a line that is not the opener again closes the block.
    test('runs to the end without a line like the opener', () {
      for (final source in [
        '---\na: 1\n...\n# H\n',
        '---\na: 1\n---   \n# H\n',
        '---\na: 1\n+++\n# H\n',
        '+++\na = 1\n---\n# H\n',
        '---\na: 1\n# H\n',
      ]) {
        expect(_roleOf('# H', source, 'markdown'), CodeRole.comment);
      }
    });

    // Reddens when the search for the closer starts after the second line, or
    // when a later rule of dashes is taken into the block.
    test('ends at the first line like the opener', () {
      for (final delimiter in ['---', '+++']) {
        expect(_runs('$delimiter\n$delimiter\n# H\n', 'markdown'), [
          (delimiter, CodeRole.string),
          ('\n', CodeRole.plain),
          (delimiter, CodeRole.string),
          ('\n', CodeRole.plain),
          ('# H', CodeRole.section),
          ('\n', CodeRole.plain),
        ]);
      }
      expectClosed('---\na: 1\n---\n# H\n\n---\n\n# I\n', 'a');
    });
  });

  // Reddens when the info string is taken as written, or up to its end.
  test('the language is the info string up to a comma, in any case', () {
    for (final (info, language, code) in [
      ('Diff', 'diff', '+a'),
      ('DIFF', 'diff', '+a'),
      ('diff,foo', 'diff', '+a'),
      ('patch', 'diff', '+a'),
      ('Markdown', 'markdown', '# H'),
      ('ruby,linenos', 'ruby', 'def a; end'),
    ]) {
      final runs = _runs(code, info);
      expect(runs, _runs(code, language), reason: info);
      expect(
        runs.map((run) => run.$2),
        contains(isNot(CodeRole.plain)),
        reason: info,
      );
    }
    for (final info in ['foo', '', null]) {
      expect(_runs('final a = 1;', info), [('final a = 1;', CodeRole.plain)]);
    }
  });
}
