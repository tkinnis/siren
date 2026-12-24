import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_engine_flutter/markdown_engine_flutter.dart';
import 'package:siren/raw_view.dart';
import 'package:siren/rendered_view.dart';
import 'package:siren/theme.dart';

import 'support/siren_harness.dart';

void main() {
  void expectCodeFont(TextStyle style) {
    expect(style.fontFamily, 'monospace');
    expect(style.fontFamilyFallback, MarkdownThemeData.defaultCodeFontFallback);
  }

  // Reddens when any one of the four draws in a font of its own, or when the
  // raw view's gutter keeps a line height the text does not have.
  testWidgets('code draws in one font in every place Siren draws it', (
    WidgetTester tester,
  ) async {
    const source =
        '### Open (`Cmd+P`)\n\n**bold `strong code`**\n\n'
        '```text\nbody code\n```\n';
    final appState = await openSource(tester, source);
    await pumpSirenView(tester, appState);

    final view = find.byType(RenderedView);
    final inHeading = drawnStyle(view, 'Cmd+P');
    expectCodeFont(inHeading);
    expect(inHeading.fontWeight, drawnStyle(view, 'Open (').fontWeight);
    expect(inHeading.fontWeight, isNotNull);
    final inStrong = drawnStyle(view, 'strong code');
    expectCodeFont(inStrong);
    expect(inStrong.fontWeight, drawnStyle(view, 'bold ').fontWeight);
    expect(inStrong.fontWeight!.value, greaterThan(400));

    final body = drawnStyle(codeBody, 'body code');
    expectCodeFont(body);
    expect(body.fontSize, appState.fontSize * 0.9);
    expect(body.height, 1.45);

    appState.setRenderedView(false);
    await pumpSirenView(tester, appState);
    final raw = find.byType(MarkdownRawView);
    for (final text in <String>['body code', '7']) {
      final style = drawnStyle(raw, text);
      expectCodeFont(style);
      expect(style.fontSize, appState.fontSize);
      expect(style.height, 1.45);
    }
  });

  final wideLine = List<String>.filled(60, 'word').join(' ');

  /// How far the code in [body] is scrolled sideways.
  double scrolledBy(WidgetTester tester, Finder body) {
    final text = paragraphsIn(body).single;
    return tester.getTopLeft(body).dx + 16 - text.localToGlobal(Offset.zero).dx;
  }

  Future<void> scrollSideways(
    WidgetTester tester,
    Finder body,
    double delta,
  ) async {
    await tester.sendEventToBinding(
      PointerScrollEvent(
        position: tester.getCenter(body),
        scrollDelta: Offset(delta, 0),
      ),
    );
    await tester.pumpAndSettle();
  }

  // Reddens when the code wraps (more lines than the source has), or when it
  // is cut off at the edge of the card with no way to reach the rest.
  for (final double width in <double>[900, 420]) {
    testWidgets('a long line of code scrolls sideways at $width px', (
      WidgetTester tester,
    ) async {
      final appState = await openSource(
        tester,
        '```text\n$wideLine\nshort\n```\n\n'
        '    $wideLine\n    short\n\n'
        '<pre>$wideLine\nshort</pre>\n',
      );
      await pumpSirenView(tester, appState, size: Size(width, 900));

      expect(codeBody, findsNWidgets(3));
      for (var i = 0; i < 3; i++) {
        final body = codeBody.at(i);
        final text = paragraphsIn(body).single;
        expect(
          lineRectOf(text, 'short').top - lineRectOf(text, 'word').top,
          closeTo(lineRectOf(text, 'word').height, 1),
        );
        expect(text.size.width, greaterThan(tester.getSize(body).width));
        final thumb = SirenTheme.markdownTheme(
          Brightness.light,
          appState.fontSize,
        ).resolveScrollbarThumbColor();
        expect(body, paints..rrect(color: thumb));

        await scrollSideways(tester, body, 100000);
        expect(
          lineRectOf(text, wideLine).right,
          closeTo(tester.getRect(body).right - 16, 0.01),
        );
      }
    });
  }

  // Reddens when the code's style names a weight, a slant or a decoration of
  // its own, or does not inherit.
  testWidgets('code takes the bold, italic, underline and link around it', (
    WidgetTester tester,
  ) async {
    final appState = await openSource(
      tester,
      '<b>\n<pre>bold body</pre>\n</b>\n\n'
      '<i>\n<pre>italic body</pre>\n</i>\n\n'
      '<u>\n<pre>underlined body</pre>\n</u>\n\n'
      '<a href="#target">\n<pre>linked body</pre>\n</a>\n\n'
      '${List<String>.filled(60, 'Filler.').join('\n\n')}\n\n## Target\n\n'
      '${List<String>.filled(60, 'Filler.').join('\n\n')}\n',
    );
    await pumpSirenView(tester, appState);

    final view = find.byType(RenderedView);
    expect(drawnStyle(view, 'bold body').fontWeight, FontWeight.w700);
    expect(drawnStyle(view, 'italic body').fontStyle, FontStyle.italic);
    expect(
      drawnStyle(view, 'underlined body').decoration,
      TextDecoration.underline,
    );

    final linked = paragraphWith(view, 'linked body');
    await tester.tapAt(lineRectOf(linked, 'linked body').center);
    await tester.pumpAndSettle();
    expect(
      appState.getScrollOffset(appState.currentFilePath!),
      greaterThan(1000),
    );
  });

  // Reddens when the card's colour is painted by a widget the engine does not
  // read a surface from (`Container(color:)`), which leaves it to choose the
  // text colour of a match for the page.
  testWidgets('the nearest fill behind the code is the card', (
    WidgetTester tester,
  ) async {
    final appState = await openSource(tester, '```text\nbody\n```\n');
    await pumpSirenView(tester, appState);

    RenderObject? above = paragraphsIn(codeBody).single.parent;
    Color? fill;
    while (above != null && fill == null) {
      expect(above.runtimeType.toString(), isNot('_RenderColoredBox'));
      if (above is RenderDecoratedBox) {
        fill = (above.decoration as BoxDecoration).color;
      }
      above = above.parent;
    }
    expect(fill, SirenTheme.light.extension<SirenColors>()!.codeBlockBg);
  });

  const tabRows = <(String, List<(int, int)>)>[
    ('ab\tc', <(int, int)>[(3, 8)]),
    ('abcdefg\tx', <(int, int)>[(8, 8)]),
    ('\tx', <(int, int)>[(1, 8)]),
    ('a\tb\tc', <(int, int)>[(2, 8), (4, 16)]),
    ('\u3042\t\u3044\t\u3046', <(int, int)>[(2, 8), (4, 16)]),
  ];

  // Reddens when a tab draws as a fixed run of spaces, when the tab stops are
  // counted without the letter and word spacing the reader asks for, or when
  // the text no longer holds the tab.
  for (final bool rendered in <bool>[true, false]) {
    for (final bool spaced in <bool>[false, true]) {
      testWidgets('a tab reaches the next eighth column in the '
          '${rendered ? 'rendered' : 'raw'} view'
          '${spaced ? ' with letter and word spacing' : ''}', (
        WidgetTester tester,
      ) async {
        // A tab stop counts eight spaces, and word spacing widens a space and
        // not a letter: this many letters end on the first stop, so the tab
        // after them reaches the second.
        final letters = spaced ? 10 : 8;
        final rows = <(String, List<(int, int)>)>[
          ...tabRows,
          ('${'a' * letters}\tx', <(int, int)>[(letters + 1, 16)]),
        ];
        final code = rows.map((row) => row.$1).join('\n');
        final appState = await openSource(
          tester,
          '```text\n$code\n```\n',
          rendered: rendered,
        );
        await pumpSirenView(
          tester,
          appState,
          mediaQuery: spaced
              ? (data) => data.applyTextStyleOverrides(
                  lineHeightScaleFactorOverride: null,
                  letterSpacingOverride: 2,
                  wordSpacingOverride: 4,
                  paragraphSpacingOverride: null,
                )
              : null,
        );

        final paragraph = rendered
            ? paragraphsIn(codeBody).single
            : paragraphWith(find.byType(MarkdownRawView), 'ab\tc');
        // The test font draws every character at one advance.
        final unit = advanceOf(paragraph) + (spaced ? 4 : 0);
        final text = paragraph.text.toPlainText();
        expect(text, contains(code));
        var start = text.indexOf(code);
        for (final (row, columns) in rows) {
          for (final (offset, column) in columns) {
            expect(
              columnOf(paragraph, start + offset, unit),
              closeTo(column, 0.01),
              reason: '${row.replaceAll('\t', r'\t')} at $offset',
            );
          }
          start += row.length + 1;
        }
      });
    }
  }

  // Reddens when a tab is drawn as spaces (the copy holds spaces) or when the
  // code draws in a widget the view's selection does not reach (the copy ends
  // at the code block).
  testWidgets('copies of code keep its tabs', (WidgetTester tester) async {
    final copied = captureCopies(tester);
    const code = 'if x:\n\tneedle\ty';
    final appState = await openSource(
      tester,
      'Before.\n\n```text\n$code\n```\n\nAfter.\n',
    );
    appState.showFindInFile();
    appState.setFindInFileQuery('needle');
    await pumpSirenView(tester, appState);
    expect(appState.findInFileMatchCount, 1);

    final paragraph = paragraphsIn(codeBody).single;
    final drag = await tester.startGesture(
      lineRectOf(paragraph, 'if x:').centerLeft + const Offset(1, 0),
      kind: PointerDeviceKind.mouse,
    );
    await tester.pump();
    await drag.moveTo(
      lineRectOf(paragraph, 'y').centerRight + const Offset(20, 0),
    );
    await tester.pump();
    await drag.up();
    await tester.pumpAndSettle();
    await pressWithCommand(tester, [LogicalKeyboardKey.keyC]);
    expect(copied.single, code);

    await pressWithCommand(tester, [
      LogicalKeyboardKey.keyA,
      LogicalKeyboardKey.keyC,
    ]);
    expect(copied.last, contains(code));
    expect(copied.last, contains('Before.'));
    expect(copied.last, contains('After.'));

    appState.setRenderedView(false);
    await pumpSirenView(tester, appState);
    await tester.tapAt(tester.getCenter(find.byType(MarkdownRawView)));
    await tester.pump();
    await pressWithCommand(tester, [
      LogicalKeyboardKey.keyA,
      LogicalKeyboardKey.keyC,
    ]);
    expect(copied.last, contains(code));
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

  // Reddens when an edit builds the code block anew, which scrolls it back to
  // its start under the reader.
  testWidgets('an edited code block keeps its place', (
    WidgetTester tester,
  ) async {
    String source(String code) => 'Before.\n\n```text\n$code\n```\n\nAfter.\n';
    final appState = await openSource(tester, source(wideLine));
    await pumpSirenView(tester, appState);
    final element = tester.element(codeBody);
    await scrollSideways(tester, codeBody, 400);
    expect(scrolledBy(tester, codeBody), 400);

    appState.setContent(source('$wideLine\nmore'));
    await tester.pumpAndSettle();
    expect(drawnStyle(codeBody, 'more'), isNotNull);
    expect(tester.element(codeBody), same(element));
    expect(scrolledBy(tester, codeBody), 400);

    // A code block narrower than the place it was scrolled to shows its end.
    final advance = advanceOf(paragraphsIn(codeBody).single);
    final room = tester.getSize(codeBody).width - 32;
    final columns = ((room + 100) / advance).ceil();
    appState.setContent(source('x' * columns));
    await tester.pumpAndSettle();
    expect(
      scrolledBy(tester, codeBody),
      closeTo(columns * advance - room, 0.5),
    );
  });

  // Reddens when the view makes its builders in each build: every rebuild
  // then hands the engine new delegates and it builds every block again.
  testWidgets('the view keeps its builders until a root path changes', (
    WidgetTester tester,
  ) async {
    final appState = await openSource(tester, '```text\nbody\n```\n');
    await pumpSirenView(tester, appState);
    MarkdownBuilderDelegates delegates() =>
        tester.widget<MarkdownView>(find.byType(MarkdownView)).delegates;
    final held = delegates();

    final size = drawnStyle(codeBody, 'body').fontSize!;
    appState.increaseFontSize();
    await tester.pumpAndSettle();
    expect(drawnStyle(codeBody, 'body').fontSize, greaterThan(size));
    expect(delegates(), same(held));
    final light = drawnStyle(codeBody, 'body').color;
    await pumpSirenView(tester, appState, theme: SirenTheme.dark);
    expect(drawnStyle(codeBody, 'body').color, isNot(light));
    expect(delegates(), same(held));
  });
}
