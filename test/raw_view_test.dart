import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_engine_flutter/markdown_engine_flutter.dart';
import 'package:siren/app_state.dart';
import 'package:siren/code_palette.dart';
import 'package:siren/outline_view.dart';
import 'package:siren/raw_view.dart';
import 'package:siren/rendered_view.dart';
import 'package:siren/theme.dart';

import 'support/siren_harness.dart';

void main() {
  final Finder rawView = find.byType(MarkdownRawView);

  RenderParagraph textColumn() => paragraphWith(rawView, 'line 1');
  RenderParagraph gutter() => paragraphWith(rawView, '1\n2\n3');

  for (final double? lineHeightScale in <double?>[null, 1.3]) {
    final suffix = lineHeightScale == null
        ? ''
        : ' with the line height scaled by $lineHeightScale';

    // Reddens when the jump counts a line pitch the text is not laid out
    // with, when it leaves out the inset above the first line, or when the
    // gutter and the text have different pitches.
    testWidgets('a line jump puts the line a third down the raw view$suffix', (
      WidgetTester tester,
    ) async {
      final appState = await openSource(
        tester,
        List<String>.generate(1000, (i) => 'line ${i + 1}').join('\n'),
        rendered: false,
      );
      await pumpSirenView(
        tester,
        appState,
        mediaQuery: lineHeightScale == null
            ? null
            : (data) => data.applyTextStyleOverrides(
                lineHeightScaleFactorOverride: lineHeightScale,
                letterSpacingOverride: null,
                wordSpacingOverride: null,
                paragraphSpacingOverride: null,
              ),
      );

      appState.scrollTo(800, '');
      await tester.pumpAndSettle();

      final view = tester.getRect(rawView);
      final line = lineRectOf(textColumn(), 'line 800');
      expect(line.top, closeTo(view.top + view.height / 3, 1));
      final number = lineRectOf(gutter(), '800');
      expect(number.top, closeTo(line.top, 0.01));
      expect(number.bottom, closeTo(line.bottom, 0.01));
    });
  }

  for (final theme in <ThemeData>[SirenTheme.light, SirenTheme.dark]) {
    final name = theme.brightness.name;
    final background = theme.extension<SirenColors>()!.codeBlockBg!;

    // Reddens when the raw view has colours of its own beside those of the
    // code blocks, or when it highlights front matter as Markdown.
    testWidgets('the raw view draws in the $name code colours', (
      WidgetTester tester,
    ) async {
      final appState = await openSource(
        tester,
        '---\nkey: 1\n---\n\nplain\n\n> quoted\n',
        rendered: false,
      );
      await pumpSirenView(tester, appState, theme: theme);

      expect(
        tester
            .widget<Container>(
              find
                  .descendant(of: rawView, matching: find.byType(Container))
                  .first,
            )
            .color,
        background,
      );
      final styles = highlightTheme(theme.brightness);
      for (final (text, className) in [
        ('plain', 'root'),
        ('quoted', 'quote'),
        ('key', 'attribute'),
      ]) {
        expect(drawnStyle(rawView, text).color, styles[className]!.color);
      }
    });

    // Reddens when a match's text keeps its code colour, or when its fill
    // lets so much of a selection through that the text stops reading.
    testWidgets('a match in the raw view reads in the $name theme', (
      WidgetTester tester,
    ) async {
      final appState = await openSource(
        tester,
        'needle and `needle`\n',
        rendered: false,
      );
      await pumpSirenView(tester, appState, theme: theme);
      appState.showFindInFile();
      appState.setFindInFileQuery('needle');
      await tester.pumpAndSettle();

      final selected = Color.alphaBlend(
        DefaultSelectionStyle.of(tester.element(rawView)).selectionColor!,
        background,
      );
      final fills = <Color>[];
      paragraphWith(rawView, 'needle').text.visitChildren((span) {
        final style = span.style;
        if (style?.backgroundColor case final Color fill) {
          fills.add(fill);
          final text = style!.color!;
          expect(text, markdownTextOnFill(fill: fill, surface: background));
          for (final surface in [background, selected]) {
            expect(contrastOn(text, fill, surface), greaterThanOrEqualTo(4.5));
          }
        }
        return true;
      });
      expect(fills, [
        SirenTheme.currentFindMatchColor,
        SirenTheme.findMatchColor,
      ]);
    });
  }

  // Reddens when a carriage return draws as a line of its own, which moves
  // the text away from its line numbers.
  testWidgets('a line ends once at a carriage return and line feed', (
    WidgetTester tester,
  ) async {
    final appState = await openSource(
      tester,
      List<String>.generate(20, (i) => 'line ${i + 1}').join('\r\n'),
      rendered: false,
    );
    await pumpSirenView(tester, appState);
    expect(
      lineRectOf(textColumn(), 'line 20').top,
      closeTo(lineRectOf(gutter(), '20').top, 0.01),
    );
  });

  group('a line number means the same line everywhere', () {
    // Each heading is one line and one block, so a jump one line off lands on
    // a different heading.
    const target = 40;
    final source = List<String>.generate(
      80,
      (i) => '## Heading ${i + 1}.',
    ).join('\n');

    Future<AppState> pump(WidgetTester tester, {required bool rendered}) async {
      final appState = await openSource(tester, source, rendered: rendered);
      await pumpSirenView(tester, appState, leading: const OutlineView());
      final row = find.descendant(
        of: find.byType(OutlineView),
        matching: find.text('Heading 1.'),
      );
      // The outline parses on its own reader.
      for (var i = 0; i < 100 && row.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(row, findsOneWidget);
      return appState;
    }

    Future<void> tapOutlineRow(WidgetTester tester) async {
      final row = find.descendant(
        of: find.byType(OutlineView),
        matching: find.text('Heading $target.'),
      );
      await tester.scrollUntilVisible(
        row,
        200,
        scrollable: find.descendant(
          of: find.byType(OutlineView),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.tap(row);
      await tester.pumpAndSettle();
    }

    void expectRawAtTarget(WidgetTester tester) {
      final view = tester.getRect(rawView);
      final line = lineRectOf(
        paragraphWith(rawView, 'Heading 1.'),
        'Heading $target.',
      );
      expect(line.top, closeTo(view.top + view.height / 3, 1));
    }

    void expectRenderedAtTarget(WidgetTester tester) {
      final view = find.byType(RenderedView);
      final top = tester.getRect(view).top;
      final shown = <String>[
        for (final (:box, :text) in drawnText(view))
          if (box.localToGlobal(box.size.center(Offset.zero)).dy > top)
            text.toPlainText(),
      ];
      expect(shown.first, 'Heading $target.');
    }

    // Reddens when the Outline passes a line number counted from zero.
    testWidgets('an Outline row, a Find in File step and a Global Search '
        'result reach it in the raw view', (WidgetTester tester) async {
      final appState = await pump(tester, rendered: false);
      await tapOutlineRow(tester);
      expectRawAtTarget(tester);

      appState.scrollTo(1, '');
      await tester.pumpAndSettle();
      appState.showFindInFile();
      appState.setFindInFileQuery('Heading $target.');
      await tester.pumpAndSettle();
      expectRawAtTarget(tester);

      appState.scrollTo(1, '');
      await tester.pumpAndSettle();
      appState.scrollTo(target, '## Heading $target.');
      await tester.pumpAndSettle();
      expectRawAtTarget(tester);
    });

    // Reddens when the rendered view adds one to the line of a jump with no
    // text, or to the line it falls back to when the text names no heading.
    testWidgets('an Outline row and a line jump reach it in the rendered view, '
        'with and without text', (WidgetTester tester) async {
      final appState = await pump(tester, rendered: true);
      await tapOutlineRow(tester);
      expectRenderedAtTarget(tester);

      for (final text in <String>['', '## Heading $target. as a search hit']) {
        appState.scrollTo(1, '');
        await tester.pumpAndSettle();
        appState.scrollTo(target, text);
        await tester.pumpAndSettle();
        expectRenderedAtTarget(tester);
      }
    });
  });
}
