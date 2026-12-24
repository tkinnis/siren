import 'dart:ui' show Brightness;

import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter/painting.dart';

/// What a piece of highlighted code is, as far as its colour goes.
enum CodeRole {
  plain,
  keyword,
  string,
  comment,
  number,
  literal,
  type,
  builtIn,
  function,
  title,
  params,
  variable,
  attribute,
  tag,
  meta,
  section,
  quote,
  bullet,
  code,
  emphasis,
  strong,
  link,
  regexp,
  symbol,
  subst,
  diffDeleted,
  diffInserted,
  diffChanged,
  diffRange,
  diffSeparator,
  diffHeader,
}

/// The role of each class a node of highlighted code can carry.
///
/// A class that is not here is the name of a language, around code in a
/// language inside another, and draws as the code around it does.
const Map<String, CodeRole> roleOfClass = {
  '_': CodeRole.plain,
  'class': CodeRole.plain,
  'nomarkup': CodeRole.plain,
  'operator': CodeRole.plain,
  'pattern-match': CodeRole.plain,
  'keyword': CodeRole.keyword,
  'character': CodeRole.string,
  'formula': CodeRole.string,
  'meta-string': CodeRole.string,
  'string': CodeRole.string,
  'comment': CodeRole.comment,
  'doctag': CodeRole.comment,
  'number': CodeRole.number,
  'literal': CodeRole.literal,
  'constructor': CodeRole.type,
  'module-access': CodeRole.type,
  'type': CodeRole.type,
  'typing': CodeRole.type,
  'built-in': CodeRole.builtIn,
  'built_in': CodeRole.builtIn,
  'builtin-name': CodeRole.builtIn,
  'function': CodeRole.function,
  'module-def': CodeRole.function,
  'name': CodeRole.function,
  'selector-class': CodeRole.function,
  'selector-id': CodeRole.function,
  'module': CodeRole.title,
  'title': CodeRole.title,
  'params': CodeRole.params,
  'rest_arg': CodeRole.params,
  'identifier': CodeRole.variable,
  'template-variable': CodeRole.variable,
  'variable': CodeRole.variable,
  'attr': CodeRole.attribute,
  'attribute': CodeRole.attribute,
  'selector-attr': CodeRole.attribute,
  'selector-pseudo': CodeRole.attribute,
  'selector-tag': CodeRole.tag,
  'tag': CodeRole.tag,
  'meta': CodeRole.meta,
  'meta-keyword': CodeRole.meta,
  'template-tag': CodeRole.meta,
  'section': CodeRole.section,
  'quote': CodeRole.quote,
  'bullet': CodeRole.bullet,
  'code': CodeRole.code,
  'emphasis': CodeRole.emphasis,
  'strong': CodeRole.strong,
  'link': CodeRole.link,
  'regexp': CodeRole.regexp,
  'symbol': CodeRole.symbol,
  'subst': CodeRole.subst,
  'deletion': CodeRole.diffDeleted,
  'addition': CodeRole.diffInserted,
  'diff-changed': CodeRole.diffChanged,
  'diff-range': CodeRole.diffRange,
  'diff-separator': CodeRole.diffSeparator,
  'diff-header': CodeRole.diffHeader,
};

/// The style of each class of highlighted code in [brightness], with the
/// style of the code around them under `root`.
///
/// A plain class has no style of its own, so it draws as the code around it.
/// The styles leave the font, its size and its spacing to the view. The fill
/// behind a line of a diff is translucent, so a selection, which is painted
/// under the text's own fill, shows through it.
Map<String, TextStyle> highlightTheme(Brightness brightness) =>
    brightness == Brightness.dark ? _darkTheme : _lightTheme;

/// The style of each role in [brightness].
@visibleForTesting
Map<CodeRole, TextStyle> codeRoleStyles(Brightness brightness) =>
    brightness == Brightness.dark ? _darkRoles : _lightRoles;

final Map<String, TextStyle> _lightTheme = _themeOf(_lightRoles);
final Map<String, TextStyle> _darkTheme = _themeOf(_darkRoles);

Map<String, TextStyle> _themeOf(Map<CodeRole, TextStyle> roles) => {
  'root': ?roles[CodeRole.plain],
  for (final MapEntry(key: className, value: role) in roleOfClass.entries)
    if (role != CodeRole.plain) className: ?roles[role],
};

final Map<CodeRole, TextStyle> _lightRoles = _roles(
  text: const Color(0xFF1A1A2E),
  purple: const Color(0xFF8040A0),
  blue: const Color(0xFF2060C0),
  green: const Color(0xFF1C7046),
  grey: const Color(0xFF62627C),
  orange: const Color(0xFF995200),
  teal: const Color(0xFF00705A),
  meta: const Color(0xFF3A3A52),
  diffRange: const Color(0xFF8040A0),
  deleted: (const Color(0xFF82071E), const Color(0xCCFFEBE9)),
  inserted: (const Color(0xFF116329), const Color(0xCCDAFBE1)),
  changed: (const Color(0xFF953800), const Color(0xCCFFD8B5)),
);

final Map<CodeRole, TextStyle> _darkRoles = _roles(
  text: const Color(0xFFE0E0F0),
  purple: const Color(0xFFB86BFF),
  blue: const Color(0xFF6BB8FF),
  green: const Color(0xFF6BFFB8),
  grey: const Color(0xFF9090B0),
  orange: const Color(0xFFFFB86B),
  teal: const Color(0xFF00D4AA),
  meta: const Color(0xFFC8C8E0),
  diffRange: const Color(0xFFD2A8FF),
  deleted: (const Color(0xFFFFDCD7), const Color(0xCC67060C)),
  inserted: (const Color(0xFFAFF5B4), const Color(0xCC033A16)),
  changed: (const Color(0xFFFFDFB6), const Color(0xCC5A1E02)),
);

/// The style of every role from the colours of one theme; [deleted],
/// [inserted] and [changed] are a diff line's text and the fill behind it.
Map<CodeRole, TextStyle> _roles({
  required Color text,
  required Color purple,
  required Color blue,
  required Color green,
  required Color grey,
  required Color orange,
  required Color teal,
  required Color meta,
  required Color diffRange,
  required (Color, Color) deleted,
  required (Color, Color) inserted,
  required (Color, Color) changed,
}) {
  const bold = FontWeight.bold;
  const italic = FontStyle.italic;
  TextStyle line((Color, Color) colors) =>
      TextStyle(color: colors.$1, backgroundColor: colors.$2);
  return {
    for (final role in CodeRole.values)
      role: switch (role) {
        CodeRole.plain ||
        CodeRole.params ||
        CodeRole.variable ||
        CodeRole.subst => TextStyle(color: text),
        CodeRole.emphasis => TextStyle(color: text, fontStyle: italic),
        CodeRole.strong => TextStyle(color: text, fontWeight: bold),
        CodeRole.keyword ||
        CodeRole.tag ||
        CodeRole.bullet => TextStyle(color: purple),
        CodeRole.function ||
        CodeRole.builtIn ||
        CodeRole.link => TextStyle(color: blue),
        CodeRole.title ||
        CodeRole.section ||
        CodeRole.diffSeparator => TextStyle(color: blue, fontWeight: bold),
        CodeRole.string ||
        CodeRole.regexp ||
        CodeRole.symbol ||
        CodeRole.code => TextStyle(color: green),
        CodeRole.comment => TextStyle(color: grey, fontStyle: italic),
        CodeRole.quote => TextStyle(color: grey),
        CodeRole.number ||
        CodeRole.literal ||
        CodeRole.diffHeader => TextStyle(color: orange),
        CodeRole.type || CodeRole.attribute => TextStyle(color: teal),
        CodeRole.meta => TextStyle(color: meta),
        CodeRole.diffRange => TextStyle(color: diffRange, fontWeight: bold),
        CodeRole.diffDeleted => line(deleted),
        CodeRole.diffInserted => line(inserted),
        CodeRole.diffChanged => line(changed),
      },
  };
}
