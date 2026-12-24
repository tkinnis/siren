import 'dart:io';
import 'dart:ui' show PointerDeviceKind;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_engine_flutter/markdown_engine_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:siren/app_state.dart';
import 'package:siren/code_palette.dart';
import 'package:siren/find_in_file_bar.dart';
import 'package:siren/home_screen.dart';
import 'package:siren/raw_view.dart';
import 'package:siren/rendered_view.dart';
import 'package:siren/theme.dart';

import 'support/siren_harness.dart';

void main() {
  group('Find in File Logic Tests', () {
    late AppState appState;

    setUp(() async {
      TestWidgetsFlutterBinding.ensureInitialized();
      SharedPreferences.setMockInitialValues({});
      appState = await AppState.create();
    });

    test('findMatchOffsets finds multiple case-insensitive matches', () {
      final content = 'Hello world! hello there. HELLO again.';
      final offsets = appState.findMatchOffsets(content, 'hello');

      expect(offsets.length, 3);
      expect(offsets[0], 0); // 'Hello'
      expect(offsets[1], 13); // 'hello'
      expect(offsets[2], 26); // 'HELLO'
    });

    test('findMatchOffsets returns empty list on empty query', () {
      final content = 'Hello world!';
      final offsets = appState.findMatchOffsets(content, '');

      expect(offsets.isEmpty, true);
    });

    test('getLineNumberForOffset calculates line numbers correctly', () {
      final content = 'Line 1\nLine 2\nLine 3\nLine 4';

      // 'Line 1' (offset 0)
      expect(appState.getLineNumberForOffset(content, 0), 1);

      // 'Line 2' (offset 7)
      expect(appState.getLineNumberForOffset(content, 7), 2);

      // 'Line 3' (offset 14)
      expect(appState.getLineNumberForOffset(content, 14), 3);

      // Beyond length or boundary
      expect(appState.getLineNumberForOffset(content, 100), 4);
    });

    test('findMatchOffsets finds regex matches correctly', () {
      final content = 'foo barrr baz fooo';
      final offsets = appState.findMatchOffsets(
        content,
        'bar+',
        useRegex: true,
      );

      expect(offsets.length, 1);
      expect(offsets[0], 4); // 'barrr'
    });

    // Reddens when findInFilePattern stops escaping a literal query: `a.b`
    // would match `axb`.
    test('a literal query matches its characters literally', () {
      expect(appState.findMatchOffsets('axb a.b', 'a.b'), <int>[4]);
    });

    // Reddens when an invalid regular expression throws instead of matching
    // literally.
    test('an invalid regular expression matches literally', () {
      expect(appState.findMatchOffsets('x [y', '[', useRegex: true), <int>[2]);
    });

    // Reddens when showFindInFile switches to the raw view.
    test('showFindInFile keeps the rendered view', () {
      appState.setRenderedView(true);
      appState.showFindInFile();
      expect(appState.isFindInFileVisible, isTrue);
      expect(appState.isRenderedView, isTrue);
    });
  });

  group('Find in File in the rendered view', () {
    // One match near the top, one in the rendered text of a closed
    // <details> far below the first screen (not built until scrolled to),
    // and one that exists only in the raw source (a link destination).
    final filler = List<String>.generate(
      60,
      (i) => 'Filler paragraph $i keeps the next block off the first screen.',
    ).join('\n\n');
    final source =
        '''# Find Test

The first Needle is near the top, beside [a link](needle-target.md).

$filler

<details>
<summary>Closed section</summary>

The second needle sits inside a closed disclosure.

</details>
''';

    late Directory tempDir;
    late String filePath;
    late AppState appState;

    Future<MarkdownController> pumpRenderedView(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1000, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues({});
        tempDir = Directory.systemTemp.createTempSync('siren_find_test_');
        filePath = p.canonicalize(p.join(tempDir.path, 'find.md'));
        File(filePath).writeAsStringSync(source);
        appState = await AppState.create();
        await appState.openFile(filePath);
      });
      addTearDown(() => tempDir.deleteSync(recursive: true));
      appState.setRenderedView(true);

      await tester.pumpWidget(
        MaterialApp(
          theme: SirenTheme.light,
          home: ChangeNotifierProvider<AppState>.value(
            value: appState,
            child: Scaffold(
              body: Column(
                children: [
                  if (appState.isFindInFileVisible) const FindInFileBar(),
                  Expanded(child: RenderedView(filePath: filePath)),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.widget<MarkdownView>(find.byType(MarkdownView)).controller!;
    }

    ScrollPosition scrollPosition(WidgetTester tester) => tester
        .state<ScrollableState>(
          find.descendant(
            of: find.byType(RenderedView),
            matching: find.byType(Scrollable),
          ),
        )
        .position;

    // Reddens when the rendered view's matches come from the raw source (the
    // count is 3, the link destination included) instead of
    // MarkdownController.find over the rendered text; when next/previous step
    // over the raw offsets; when the highlights are not painted through
    // setHighlights; or when the active match is not revealed (the closed
    // <details> stays closed and the view stays at the top).
    testWidgets(
      'finds, paints and reveals matches in the rendered text, including an unbuilt block inside a closed <details>',
      (WidgetTester tester) async {
        final controller = await pumpRenderedView(tester);
        appState.showFindInFile();
        appState.setFindInFileQuery('needle');
        await tester.pumpAndSettle();

        expect(appState.isRenderedView, isTrue);
        expect(appState.findInFileMatchCount, 2);
        expect(appState.findInFileActiveMatchIndex, 0);
        final highlights = controller.highlights.value;
        expect(highlights.matches, hasLength(2));
        expect(highlights.current, highlights.matches.first);
        final firstMatchOffset = scrollPosition(tester).pixels;
        // The second match is in the closed <details>, the last block.
        final detailsBlockId = highlights.matches.last.blockId;
        expect(detailsBlockId, controller.document.blocks.last.blockId);
        expect(controller.isDetailsOpen(detailsBlockId), isFalse);

        appState.nextFindMatch();
        await tester.pumpAndSettle();
        expect(appState.findInFileActiveMatchIndex, 1);
        expect(controller.highlights.value.current, highlights.matches.last);
        expect(controller.isDetailsOpen(detailsBlockId), isTrue);
        expect(
          scrollPosition(tester).pixels,
          greaterThan(firstMatchOffset + 1000.0),
        );

        appState.nextFindMatch();
        await tester.pumpAndSettle();
        expect(appState.findInFileActiveMatchIndex, 0);
        expect(controller.highlights.value.current, highlights.matches.first);

        appState.prevFindMatch();
        await tester.pumpAndSettle();
        expect(appState.findInFileActiveMatchIndex, 1);
      },
    );

    // Reddens when the raw view counts the rendered matches, when the
    // rendered matches do not follow a change of the rendered document
    // (AppState ignoring the controller's notifications), or when the
    // rendered highlights stay painted after the query is cleared.
    testWidgets(
      'the raw view counts raw-source matches and closing the bar clears the rendered highlights',
      (WidgetTester tester) async {
        final controller = await pumpRenderedView(tester);

        appState.showFindInFile();
        appState.setFindInFileQuery('needle');
        await tester.pumpAndSettle();
        expect(appState.findInFileMatchCount, 2);

        appState.setRenderedView(false);
        expect(appState.findInFileMatchCount, 3);
        expect(controller.highlights.value, MarkdownHighlights.none);

        appState.setRenderedView(true);
        expect(appState.findInFileMatchCount, 2);
        expect(controller.highlights.value.matches, hasLength(2));

        // An edit reaches the rendered view's document; its matches follow.
        appState.setContent('$source\nA third needle closes the file.\n');
        await tester.pumpAndSettle();
        expect(appState.findInFileMatchCount, 3);
        expect(controller.highlights.value.matches, hasLength(3));

        appState.hideFindInFile();
        expect(appState.findInFileMatchCount, 0);
        expect(controller.highlights.value, MarkdownHighlights.none);
      },
    );

    // Reddens when FindInFileBar counts the raw offsets instead of
    // AppState.findInFileMatchCount.
    testWidgets('the bar shows the rendered view\'s count', (
      WidgetTester tester,
    ) async {
      await pumpRenderedView(tester);
      appState.showFindInFile();
      await tester.pumpWidget(
        MaterialApp(
          theme: SirenTheme.light,
          home: ChangeNotifierProvider<AppState>.value(
            value: appState,
            child: Scaffold(
              body: Column(
                children: [
                  const FindInFileBar(),
                  Expanded(child: RenderedView(filePath: filePath)),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'needle');
      await tester.pumpAndSettle();
      expect(find.text('1 of 2'), findsOneWidget);
    });
  });

  group('Find in File in the rendered view, per file', () {
    late Directory tempDir;
    late String aPath;
    late String bPath;
    late AppState appState;

    // a.md holds `alpha` far below its first screen; b.md holds `beta` only.
    final filler = List<String>.generate(
      60,
      (i) => 'Filler paragraph $i keeps the next block off the first screen.',
    ).join('\n\n');

    Finder viewOf(String filePath) => find.byWidgetPredicate(
      (w) => w is RenderedView && w.filePath == filePath,
      skipOffstage: false,
    );

    MarkdownController controllerOf(WidgetTester tester, String filePath) =>
        tester
            .widget<MarkdownView>(
              find.descendant(
                of: viewOf(filePath),
                matching: find.byType(MarkdownView, skipOffstage: false),
              ),
            )
            .controller!;

    double scrollOf(WidgetTester tester, String filePath) => tester
        .state<ScrollableState>(
          find
              .descendant(
                of: viewOf(filePath),
                matching: find.byType(Scrollable, skipOffstage: false),
              )
              .first,
        )
        .position
        .pixels;

    Future<void> settle(WidgetTester tester) async {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pumpAndSettle();
    }

    // Mounts HomeScreen with a.md and b.md both visited and b.md active.
    // b.md's view mounts when it loads, a.md's when its tab is clicked after
    // that, so a.md's view is the one that mounted last.
    Future<void> pumpTwoTabs(WidgetTester tester) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues({});
        tempDir = Directory.systemTemp.createTempSync('siren_find_tabs_');
        aPath = p.canonicalize(p.join(tempDir.path, 'a.md'));
        bPath = p.canonicalize(p.join(tempDir.path, 'b.md'));
        File(aPath).writeAsStringSync('# A\n\n$filler\n\nThe alpha word.\n');
        File(bPath).writeAsStringSync('# B\n\nThe beta word.\n');
        appState = await AppState.create();
        await appState.openFile(aPath);
        await appState.openFile(bPath);
      });
      addTearDown(() => tempDir.deleteSync(recursive: true));
      appState.setRenderedView(true);

      await tester.pumpWidget(
        ChangeNotifierProvider<AppState>.value(
          value: appState,
          child: MaterialApp(theme: SirenTheme.light, home: const HomeScreen()),
        ),
      );
      await settle(tester);
      appState.setActiveTab(0);
      await settle(tester);
      appState.setActiveTab(1);
      await settle(tester);
      expect(viewOf(aPath), findsOneWidget);
      expect(viewOf(bPath), findsOneWidget);
      expect(appState.currentFilePath, bPath);
    }

    // Reddens when the rendered target is the view that attached last
    // instead of the active file's view: with b.md active, `alpha` counts
    // a.md's match and paints it on the hidden a.md; on a.md, a.md's own
    // match is neither counted nor revealed; and the highlights of the tab
    // left behind stay painted.
    testWidgets(
      'searches, paints and reveals the active tab\'s view as tabs switch',
      (WidgetTester tester) async {
        await pumpTwoTabs(tester);
        final a = controllerOf(tester, aPath);
        final b = controllerOf(tester, bPath);

        appState.showFindInFile();
        appState.setFindInFileQuery('alpha');
        await settle(tester);
        expect(appState.findInFileMatchCount, 0);
        expect(a.highlights.value, MarkdownHighlights.none);

        appState.setFindInFileQuery('beta');
        await settle(tester);
        expect(appState.findInFileMatchCount, 1);
        expect(b.highlights.value.matches, hasLength(1));
        expect(find.text('1 of 1'), findsOneWidget);

        appState.setActiveTab(0);
        await settle(tester);
        expect(appState.findInFileMatchCount, 0);
        expect(b.highlights.value, MarkdownHighlights.none);

        expect(scrollOf(tester, aPath), 0.0);
        appState.setFindInFileQuery('alpha');
        await settle(tester);
        expect(appState.findInFileMatchCount, 1);
        expect(a.highlights.value.matches, hasLength(1));
        expect(a.highlights.value.current, a.highlights.value.matches.single);
        expect(b.highlights.value, MarkdownHighlights.none);
        expect(scrollOf(tester, aPath), greaterThan(1000.0));
        expect(scrollOf(tester, bPath), 0.0);

        // Closing the other tab keeps a.md's view as the target.
        appState.closeFile(bPath);
        await settle(tester);
        expect(appState.currentFilePath, aPath);
        expect(appState.findInFileMatchCount, 1);
        expect(
          controllerOf(tester, aPath).highlights.value.matches,
          hasLength(1),
        );

        appState.hideFindInFile();
        await settle(tester);
        expect(
          controllerOf(tester, aPath).highlights.value,
          MarkdownHighlights.none,
        );
      },
      // HomeScreen builds the macOS menu bar.
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );

    // Reddens when Raw -> Rendered (which mounts every visited tab's view
    // again, the last tab last) leaves the last tab's view as the target.
    testWidgets(
      'after Raw and back to Rendered the active tab\'s view is searched',
      (WidgetTester tester) async {
        await pumpTwoTabs(tester);
        appState.setActiveTab(0);
        await settle(tester);
        appState.showFindInFile();
        appState.setRenderedView(false);
        await settle(tester);
        appState.setRenderedView(true);
        await settle(tester);

        appState.setFindInFileQuery('alpha');
        await settle(tester);
        expect(appState.currentFilePath, aPath);
        expect(appState.findInFileMatchCount, 1);
        expect(
          controllerOf(tester, aPath).highlights.value.matches,
          hasLength(1),
        );
        expect(
          controllerOf(tester, bPath).highlights.value,
          MarkdownHighlights.none,
        );
      },
      // HomeScreen builds the macOS menu bar.
      variant: TargetPlatformVariant.only(TargetPlatform.macOS),
    );
  });

  group('Find in File in the rendered view, what it counts and paints', () {
    late Directory tempDir;
    late AppState appState;

    Future<MarkdownController> pumpSource(
      WidgetTester tester,
      String source, {
      ThemeData? theme,
    }) async {
      await tester.binding.setSurfaceSize(const Size(1000, 2400));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      late String filePath;
      await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues({});
        tempDir = Directory.systemTemp.createTempSync('siren_find_paint_');
        filePath = p.canonicalize(p.join(tempDir.path, 'paint.md'));
        File(filePath).writeAsStringSync(source);
        appState = await AppState.create();
        await appState.openFile(filePath);
        await MarkdownBuiltInRenderers.warmUp();
      });
      addTearDown(() => tempDir.deleteSync(recursive: true));
      appState.setRenderedView(true);
      await tester.pumpWidget(
        MaterialApp(
          theme: theme ?? SirenTheme.light,
          home: ChangeNotifierProvider<AppState>.value(
            value: appState,
            child: Scaffold(body: RenderedView(filePath: filePath)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return tester.widget<MarkdownView>(find.byType(MarkdownView)).controller!;
    }

    // The ids of the code blocks drawn, in reading order.
    List<String> codeBlockIds() => [
      for (final element
          in find
              .byWidgetPredicate(
                (w) =>
                    w.key is ValueKey<String> &&
                    (w.key! as ValueKey<String>).value.startsWith(
                      'code-block-text-',
                    ),
              )
              .evaluate())
        (element.widget.key! as ValueKey<String>).value.substring(
          'code-block-text-'.length,
        ),
    ];

    // The painted pieces of the code block with [blockId]: (text, background).
    List<(String, Color?)> codeBlockPieces(String blockId) {
      final painted = paragraphsIn(
        find.byKey(ValueKey<String>('code-block-text-$blockId')),
      ).single.text;
      final pieces = <(String, Color?)>[];
      painted.visitChildren((span) {
        if (span is TextSpan && span.text != null) {
          pieces.add((span.text!, span.style?.backgroundColor));
        }
        return true;
      });
      return pieces;
    }

    // Reddens when Siren's code block view draws its text in a widget the
    // engine does not paint matches in (the match is counted and revealed but
    // invisible), or when matches in display math and Mermaid source, which
    // the view draws as pictures, are counted.
    testWidgets(
      'paints matches in code blocks and counts none it cannot show',
      (WidgetTester tester) async {
        final controller = await pumpSource(tester, r'''# Paint

```dart
final needle = 1;
```

- item

  ```text
  nested needle
  ```

$$
needle
$$

```mermaid
flowchart LR
  A[needle] --> B
```

- other

  ```text
  no match here
  ```
''');
        appState.showFindInFile();
        appState.setFindInFileQuery('needle');
        await tester.pumpAndSettle();

        expect(appState.findInFileMatchCount, 2);
        final topCode = controller.document.blocks
            .whereType<CodeBlockNode>()
            .first;
        List<(String, Color?)> paintedIn(String blockId) =>
            codeBlockPieces(blockId)
                .where((piece) => piece.$2 != null)
                .toList();

        expect(paintedIn(topCode.blockId), <(String, Color?)>[
          ('needle', SirenTheme.currentFindMatchColor),
        ]);
        expect(
          codeBlockPieces(topCode.blockId).map((piece) => piece.$1).join(),
          'final needle = 1;',
        );

        final otherKeys = codeBlockIds()
            .where((id) => id != topCode.blockId)
            .toList();
        expect(otherKeys, hasLength(2));
        List<List<(String, Color?)>> nestedPainted() =>
            otherKeys.map(paintedIn).toList();
        expect(nestedPainted(), <List<(String, Color?)>>[
          <(String, Color?)>[('needle', SirenTheme.findMatchColor)],
          <(String, Color?)>[],
        ]);

        appState.nextFindMatch();
        await tester.pumpAndSettle();
        expect(paintedIn(topCode.blockId), <(String, Color?)>[
          ('needle', SirenTheme.findMatchColor),
        ]);
        expect(nestedPainted(), <List<(String, Color?)>>[
          <(String, Color?)>[('needle', SirenTheme.currentFindMatchColor)],
          <(String, Color?)>[],
        ]);

        appState.hideFindInFile();
        await tester.pumpAndSettle();
        expect(paintedIn(topCode.blockId), isEmpty);
        expect(nestedPainted(), <List<(String, Color?)>>[
          <(String, Color?)>[],
          <(String, Color?)>[],
        ]);
      },
    );

    // Reddens when the code of a `<pre>` draws in a widget the engine does not
    // paint matches in: the match is counted and revealed but unpainted.
    testWidgets('paints a match in a code block inside an HTML block', (
      WidgetTester tester,
    ) async {
      await pumpSource(tester, '''# Html code

<div>
<pre><code class="language-dart">final needle = 1;</code></pre>
</div>
''');
      appState.showFindInFile();
      appState.setFindInFileQuery('needle');
      await tester.pumpAndSettle();

      expect(appState.findInFileMatchCount, 1);
      expect(
        codeBlockPieces(codeBlockIds().single)
            .where((piece) => piece.$2 != null)
            .toList(),
        <(String, Color?)>[('needle', SirenTheme.currentFindMatchColor)],
      );
    });

    // An edit to a code block between unchanged neighbours keeps the block's
    // id, and the view keeps its code block widget, so the ranges found in
    // the old text must not paint the new text.
    //
    // Reddens when ranges are painted by block id alone: in the frame that
    // draws the edited text, the ranges found in the old text paint `the ne`
    // at the old offsets until Find in File finds the query again.
    testWidgets(
      'an edited code block paints only the matches in its new text',
      (WidgetTester tester) async {
        final controller = await pumpSource(
          tester,
          '# Edit\n\n```text\nneedle first\n```\n\nAfter.\n',
        );
        appState.showFindInFile();
        appState.setFindInFileQuery('needle');
        await tester.pumpAndSettle();

        final blockId = controller.document.blocks
            .whereType<CodeBlockNode>()
            .single
            .blockId;
        List<(String, Color?)> painted() =>
            codeBlockPieces(blockId)
                .where((piece) => piece.$2 != null)
                .toList();
        expect(painted(), <(String, Color?)>[
          ('needle', SirenTheme.currentFindMatchColor),
        ]);

        appState.setContent(
          '# Edit\n\n```text\nthe needle moved\n```\n\nAfter.\n',
        );
        for (var frame = 0; frame < 4; frame++) {
          await tester.pump();
          expect(
            controller.document.blocks
                .whereType<CodeBlockNode>()
                .single
                .blockId,
            blockId,
          );
          expect(
            codeBlockPieces(blockId).map((piece) => piece.$1).join(),
            'the needle moved',
          );
          expect(
            painted().map((piece) => piece.$1),
            everyElement('needle'),
            reason: 'frame $frame',
          );
        }
        await tester.pumpAndSettle();
        expect(painted(), <(String, Color?)>[
          ('needle', SirenTheme.currentFindMatchColor),
        ]);
      },
    );

    // Reddens when the text of a match in a keycap, an alert's title or a
    // footnote reference is counted and drawn without the match's fill.
    for (final (what, source, query) in const <(String, String, String)>[
      ('a keycap', 'Press <kbd>Needle</kbd> twice.\n', 'needle'),
      ('an alert title', '> [!IMPORTANT]\n> Read this.\n', 'important'),
      ('a footnote reference', 'Noted[^a].\n\n[^a]: Below.\n', '1'),
    ]) {
      testWidgets('paints a match in $what', (WidgetTester tester) async {
        await pumpSource(tester, source);
        appState.showFindInFile();
        appState.setFindInFileQuery(query);
        await tester.pumpAndSettle();
        expect(appState.findInFileMatchCount, 1);

        final painted = <String>[];
        for (final (box: _, :text) in drawnText(find.byType(MarkdownView))) {
          text.visitChildren((span) {
            if (span is TextSpan &&
                span.style?.backgroundColor ==
                    SirenTheme.currentFindMatchColor) {
              painted.add(span.text ?? '');
            }
            return true;
          });
        }
        expect(painted.join().toLowerCase(), query);
      });
    }

    // Reddens when an image's alt, a formula's source or a diagram's source is
    // counted: the count then names matches the reader cannot see.
    testWidgets('counts no match in what draws as a picture', (
      WidgetTester tester,
    ) async {
      await pumpSource(tester, r'''# Pictures

![needle](missing.png) and $needle$ inline, one needle in text.

$$
needle
$$
''');
      appState.showFindInFile();
      appState.setFindInFileQuery('needle');
      await tester.pumpAndSettle();
      expect(appState.findInFileMatchCount, 1);
    });

    // Reddens when the code draws in a widget the engine cannot reach into:
    // the step stops at the code block and the match stays past its right
    // edge.
    for (final bool inLongList in <bool>[false, true]) {
      testWidgets('a match at the end of a long code line scrolls into view'
          '${inLongList ? ' in an item of a long list' : ''}', (
        WidgetTester tester,
      ) async {
        final line = '${List<String>.filled(60, 'word').join(' ')} needle';
        final block = '```text\n$line\n```';
        final controller = await pumpSource(
          tester,
          inLongList
              ? <String>[
                  for (var i = 1; i <= 200; i++)
                    i == 150
                        ? '- Item $i\n\n  ${block.replaceAll('\n', '\n  ')}'
                        : '- Item $i',
                ].join('\n')
              : '# Reveal\n\n$block\n',
        );
        expect(codeBody, inLongList ? findsNothing : findsOneWidget);
        final match = controller.find('needle').single;
        final reveal = controller.revealMatch(match);
        await tester.pumpAndSettle();
        expect(await reveal, MarkdownRevealResult.matchShown);

        final shown = tester.getRect(codeBody);
        final needle = lineRectOf(paragraphsIn(codeBody).single, 'needle');
        expect(needle.left, greaterThanOrEqualTo(shown.left));
        expect(needle.right, lessThanOrEqualTo(shown.right));
        final view = tester.getRect(find.byType(RenderedView));
        expect(needle.top, greaterThanOrEqualTo(view.top));
        expect(needle.bottom, lessThanOrEqualTo(view.bottom));
      });
    }

    // Reddens when the code block paints its own match colours: the text on
    // the match is then not the one that reads on the card.
    for (final bool dark in <bool>[false, true]) {
      testWidgets('the text of a match in code reads on its fill in the '
          '${dark ? 'dark' : 'light'} theme', (WidgetTester tester) async {
        await pumpSource(
          tester,
          '```dart\n// needle\nfinal needle = 1;\n```\n',
          theme: dark ? SirenTheme.dark : SirenTheme.light,
        );
        final card = (dark ? SirenTheme.dark : SirenTheme.light)
            .extension<SirenColors>()!
            .codeBlockBg!;
        appState.showFindInFile();
        // `final` is a keyword, `needle` a comment and then plain code.
        for (final (query, count) in <(String, int)>[
          ('final', 1),
          ('needle', 2),
        ]) {
          appState.setFindInFileQuery(query);
          await tester.pumpAndSettle();
          expect(appState.findInFileMatchCount, count);
          final fills = <Color>[];
          paragraphsIn(codeBody).single.text.visitChildren((span) {
            final style = span.style;
            if (style?.backgroundColor case final Color fill) {
              fills.add(fill);
              expect(
                style!.color,
                markdownTextOnFill(fill: fill, surface: card),
              );
              expect(
                contrastOn(style.color!, fill, card),
                greaterThanOrEqualTo(4.5),
              );
            }
            return true;
          });
          expect(fills, <Color>[
            SirenTheme.currentFindMatchColor,
            if (count == 2) SirenTheme.findMatchColor,
          ]);
        }
      });
    }

    // Reddens when a match hides the fill of the diff line it is on, or when
    // its text colour is chosen for the card alone.
    for (final theme in <ThemeData>[SirenTheme.light, SirenTheme.dark]) {
      testWidgets('a match on a ${theme.brightness.name} diff line is painted '
          'over the line\'s fill', (WidgetTester tester) async {
        await pumpSource(
          tester,
          '```diff\n-needle\n+needle\n!needle\n```\n',
          theme: theme,
        );
        final card = theme.extension<SirenColors>()!.codeBlockBg!;
        final styles = highlightTheme(theme.brightness);
        appState.showFindInFile();
        appState.setFindInFileQuery('needle');
        await tester.pumpAndSettle();

        final painted = <(Color, Color)>[];
        void visit(InlineSpan span, TextStyle inherited) {
          if (span is! TextSpan) return;
          final style = inherited.merge(span.style);
          if (span.text == 'needle') {
            painted.add((
              Color.alphaBlend(style.backgroundColor!, card),
              style.color!,
            ));
          }
          for (final child in span.children ?? const <InlineSpan>[]) {
            visit(child, style);
          }
        }

        visit(paragraphsIn(codeBody).single.text, const TextStyle());
        expect(painted, hasLength(3));
        for (final (i, className) in [
          'deletion',
          'addition',
          'diff-changed',
        ].indexed) {
          final fill = i == 0
              ? SirenTheme.currentFindMatchColor
              : SirenTheme.findMatchColor;
          final line = Color.alphaBlend(
            styles[className]!.backgroundColor!,
            card,
          );
          final (background, text) = painted[i];
          final expected = Color.alphaBlend(fill, line);
          for (final (actual, wanted) in [
            (background.r, expected.r),
            (background.g, expected.g),
            (background.b, expected.b),
          ]) {
            expect(actual, closeTo(wanted, 0.01), reason: className);
          }
          expect(text, markdownTextOnFill(fill: fill, surface: line));
          expect(contrastOn(text, background), greaterThanOrEqualTo(4.5));
        }
      });
    }

    // Pins what docs/features.md says: an HTML block is searched as the
    // text it draws, so tag names and attribute values do not match. Reddens
    // when SirenMarkdownOptions draws raw HTML as written (resolveHtml:
    // false): the block is searched as its markup and `td` matches the tags
    // `<td>` and `</td>`.
    testWidgets('searches an HTML block as the text it draws', (
      WidgetTester tester,
    ) async {
      final controller = await pumpSource(tester, '''# Html

<table>
<tr><td>Cell value</td></tr>
</table>
''');
      appState.showFindInFile();
      appState.setFindInFileQuery('td');
      await tester.pumpAndSettle();
      expect(appState.findInFileMatchCount, 0);

      appState.setFindInFileQuery('cell value');
      await tester.pumpAndSettle();
      expect(appState.findInFileMatchCount, 1);
      final htmlBlock = controller.document.blocks
          .whereType<HtmlBlockNode>()
          .single;
      expect(
        controller.highlights.value.matches.map((m) => m.blockId).toSet(),
        <String>{htmlBlock.blockId},
      );
    });
  });
  group('Find in File in the raw view', () {
    // Reddens when the raw view finds its matches again inside each
    // highlighted token instead of painting AppState's ranges: the first
    // match crosses from the bold token into plain text, so it goes
    // unpainted and the active colour lands on the second match.
    testWidgets('paints a match that crosses highlighted tokens', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1000, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      late Directory tempDir;
      late String filePath;
      late AppState appState;
      await tester.runAsync(() async {
        SharedPreferences.setMockInitialValues({});
        tempDir = Directory.systemTemp.createTempSync('siren_find_raw_');
        filePath = p.canonicalize(p.join(tempDir.path, 'raw.md'));
        File(filePath).writeAsStringSync('A **bold** move.\n\nbold move\n');
        appState = await AppState.create();
        await appState.openFile(filePath);
      });
      addTearDown(() => tempDir.deleteSync(recursive: true));
      appState.setRenderedView(false);

      await tester.pumpWidget(
        MaterialApp(
          theme: SirenTheme.light,
          home: ChangeNotifierProvider<AppState>.value(
            value: appState,
            child: Scaffold(body: MarkdownRawView(filePath: filePath)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      appState.showFindInFile();
      appState.setFindInFileQuery(r'd\**\s+mo', useRegex: true);
      await tester.pumpAndSettle();
      expect(appState.findInFileMatchCount, 2);

      Map<Color?, List<String>> painted() {
        final span = paragraphWith(find.byType(MarkdownRawView), 'move').text;
        final byColor = <Color?, List<String>>{};
        Color? last;
        span.visitChildren((child) {
          if (child is TextSpan && child.text != null) {
            final color = child.style?.backgroundColor;
            if (color != null) {
              final runs = byColor.putIfAbsent(color, () => <String>[]);
              if (color == last) {
                runs.last += child.text!;
              } else {
                runs.add(child.text!);
              }
            }
            last = color;
          }
          return true;
        });
        return byColor;
      }

      expect(painted(), <Color?, List<String>>{
        SirenTheme.currentFindMatchColor: <String>['d** mo'],
        SirenTheme.findMatchColor: <String>['d mo'],
      });

      appState.nextFindMatch();
      await tester.pumpAndSettle();
      expect(painted(), <Color?, List<String>>{
        SirenTheme.findMatchColor: <String>['d** mo'],
        SirenTheme.currentFindMatchColor: <String>['d mo'],
      });
    });
  });

  group('Find in File bar keys', () {
    late AppState appState;

    final findField = find.descendant(
      of: find.byType(FindInFileBar),
      matching: find.byType(TextField),
    );

    EditableTextState editable(WidgetTester tester) =>
        tester.state<EditableTextState>(
          find.descendant(of: findField, matching: find.byType(EditableText)),
        );

    // Mounts HomeScreen with the bar over a file of five matches, the caret
    // after the first two letters of the typed query.
    Future<void> pumpBar(WidgetTester tester, {bool rendered = false}) async {
      await tester.binding.setSurfaceSize(const Size(1400, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      appState = await openSource(
        tester,
        'needle one\n\nneedle two\n\nneedle three\n\nneedle four\n\n'
        'needle five\n',
        rendered: rendered,
      );
      await tester.pumpWidget(
        ChangeNotifierProvider<AppState>.value(
          value: appState,
          child: MaterialApp(theme: SirenTheme.light, home: const HomeScreen()),
        ),
      );
      await tester.pumpAndSettle();
      appState.showFindInFile();
      await tester.pumpAndSettle();
      await tester.enterText(findField, 'needle');
      tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'needle',
          selection: TextSelection.collapsed(offset: 2),
        ),
      );
      await tester.pumpAndSettle();
      expect(appState.findInFileMatchCount, 5);
      expect(appState.findInFileActiveMatchIndex, 0);
    }

    // What macOS does with a key the framework leaves unhandled: Enter goes
    // on to the text input, which submits the field.
    Future<void> submitUnlessHandled(WidgetTester tester, bool handled) async {
      if (!handled && tester.testTextInput.hasAnyClients) {
        await tester.testTextInput.receiveAction(TextInputAction.done);
      }
    }

    // One press of [key] as macOS delivers it, held for [repeats] repeats.
    // Whether the framework handled the press and every repeat.
    Future<bool> press(
      WidgetTester tester,
      LogicalKeyboardKey key, {
      bool shift = false,
      int repeats = 0,
    }) async {
      if (shift) await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      var handled = await tester.sendKeyDownEvent(key);
      await submitUnlessHandled(tester, handled);
      for (var i = 0; i < repeats; i++) {
        final repeatHandled = await tester.sendKeyRepeatEvent(key);
        await submitUnlessHandled(tester, repeatHandled);
        handled = handled && repeatHandled;
      }
      await tester.sendKeyUpEvent(key);
      if (shift) await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await tester.pumpAndSettle();
      return handled;
    }

    void expectFieldKept(WidgetTester tester) {
      expect(editable(tester).widget.focusNode.hasFocus, isTrue);
      expect(
        editable(tester).textEditingValue,
        const TextEditingValue(
          text: 'needle',
          selection: TextSelection.collapsed(offset: 2),
        ),
      );
    }

    // HomeScreen builds the macOS menu bar, and the platform decides what a
    // click outside a field does.
    final macOS = TargetPlatformVariant.only(TargetPlatform.macOS);

    // Reddens when the bar's key handler returns ignored for Enter it steps
    // for (the platform's submit steps a second match), or leaves numpad Enter
    // or a repeat to the submit.
    testWidgets('Enter steps one match a press and keeps the field', (
      WidgetTester tester,
    ) async {
      await pumpBar(tester);
      await press(tester, LogicalKeyboardKey.enter);
      expect(appState.findInFileActiveMatchIndex, 1);
      expectFieldKept(tester);
      await press(tester, LogicalKeyboardKey.enter);
      expect(appState.findInFileActiveMatchIndex, 2);
      expectFieldKept(tester);
      expect(await press(tester, LogicalKeyboardKey.numpadEnter), isTrue);
      expect(appState.findInFileActiveMatchIndex, 3);
      expectFieldKept(tester);
      // The press and two repeats: 4, then around to 0 and 1.
      expect(await press(tester, LogicalKeyboardKey.enter, repeats: 2), isTrue);
      expect(appState.findInFileActiveMatchIndex, 1);
      expectFieldKept(tester);
    }, variant: macOS);

    // Reddens when Shift is not read (the index goes up) or when Shift+Enter
    // is left to the platform's submit as well (it steps back twice, to 3).
    testWidgets('Shift+Enter steps one match back a press', (
      WidgetTester tester,
    ) async {
      await pumpBar(tester);
      await press(tester, LogicalKeyboardKey.enter, shift: true);
      expect(appState.findInFileActiveMatchIndex, 4);
      expectFieldKept(tester);
      await press(tester, LogicalKeyboardKey.numpadEnter, shift: true);
      expect(appState.findInFileActiveMatchIndex, 3);
      await press(tester, LogicalKeyboardKey.enter, shift: true, repeats: 1);
      expect(appState.findInFileActiveMatchIndex, 1);
      expectFieldKept(tester);
    }, variant: macOS);

    // Reddens when Enter, or the reveal of a match in the rendered view, takes
    // the focus out of the bar, where Esc does not reach it.
    testWidgets('Esc closes the bar after Enter', (WidgetTester tester) async {
      await pumpBar(tester, rendered: true);
      await press(tester, LogicalKeyboardKey.enter);
      expect(appState.findInFileActiveMatchIndex, 1);
      expectFieldKept(tester);
      await press(tester, LogicalKeyboardKey.escape);
      expect(appState.isFindInFileVisible, isFalse);
      expect(find.byType(FindInFileBar), findsNothing);
    }, variant: macOS);

    // Reddens when a click on the bar counts as outside the field, which
    // unfocuses it on macOS: Enter and Esc then do nothing.
    testWidgets('the arrows step one match and keep the field', (
      WidgetTester tester,
    ) async {
      await pumpBar(tester);
      await tester.tap(
        find.byIcon(Icons.keyboard_arrow_down),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(appState.findInFileActiveMatchIndex, 1);
      expectFieldKept(tester);
      await press(tester, LogicalKeyboardKey.enter);
      expect(appState.findInFileActiveMatchIndex, 2);
      await tester.tap(
        find.byIcon(Icons.keyboard_arrow_up),
        kind: PointerDeviceKind.mouse,
      );
      await tester.pumpAndSettle();
      expect(appState.findInFileActiveMatchIndex, 1);
      expectFieldKept(tester);
      await press(tester, LogicalKeyboardKey.escape);
      expect(find.byType(FindInFileBar), findsNothing);
    }, variant: macOS);

    // Reddens when the key handler takes Enter or Esc from an input method
    // that is composing (the first press steps or closes), when a submit the
    // input method sends does not step or, without onEditingComplete, takes
    // the field's focus, when a submit leaves the composing range set, which
    // would keep Esc from closing the bar, or when an empty composing range,
    // which macOS sends once the marked text is deleted, counts as composing.
    testWidgets('a composing input method gets Enter and Esc first', (
      WidgetTester tester,
    ) async {
      await pumpBar(tester);
      void compose() => tester.testTextInput.updateEditingValue(
        const TextEditingValue(
          text: 'needle',
          selection: TextSelection.collapsed(offset: 6),
          composing: TextRange(start: 0, end: 6),
        ),
      );
      compose();
      await tester.pump();
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.enter), isFalse);
      expect(await tester.sendKeyEvent(LogicalKeyboardKey.escape), isFalse);
      await tester.pumpAndSettle();
      expect(appState.findInFileActiveMatchIndex, 0);
      expect(find.byType(FindInFileBar), findsOneWidget);

      // An input method that commits its text and passes Enter on submits.
      await press(tester, LogicalKeyboardKey.enter);
      expect(appState.findInFileActiveMatchIndex, 1);
      expect(editable(tester).widget.focusNode.hasFocus, isTrue);
      expect(editable(tester).textEditingValue.composing, TextRange.empty);
      compose();
      await tester.pump();
      await press(tester, LogicalKeyboardKey.enter, shift: true);
      expect(appState.findInFileActiveMatchIndex, 0);
      expect(editable(tester).textEditingValue.composing, TextRange.empty);

      // With its marked text deleted, the input method has nothing to commit.
      const emptied = TextEditingValue(
        text: 'needle',
        selection: TextSelection.collapsed(offset: 6),
        composing: TextRange.collapsed(6),
      );
      tester.testTextInput.updateEditingValue(emptied);
      await tester.pump();
      expect(editable(tester).textEditingValue, emptied);
      expect(await press(tester, LogicalKeyboardKey.enter), isTrue);
      expect(appState.findInFileActiveMatchIndex, 1);
      expect(editable(tester).textEditingValue, emptied);
      expect(await press(tester, LogicalKeyboardKey.escape), isTrue);
      expect(find.byType(FindInFileBar), findsNothing);
    }, variant: macOS);

    // Reddens when the bar's key handler keeps keys it does not use from the
    // window's shortcuts.
    testWidgets('Cmd+G and Cmd+Shift+G step from the field', (
      WidgetTester tester,
    ) async {
      await pumpBar(tester);
      await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
      await press(tester, LogicalKeyboardKey.keyG);
      expect(appState.findInFileActiveMatchIndex, 1);
      await press(tester, LogicalKeyboardKey.keyG);
      expect(appState.findInFileActiveMatchIndex, 2);
      await press(tester, LogicalKeyboardKey.keyG, shift: true);
      expect(appState.findInFileActiveMatchIndex, 1);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
      expectFieldKept(tester);
    }, variant: macOS);
  });
}
