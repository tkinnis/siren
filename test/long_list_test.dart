import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_engine/markdown_engine.dart' show ListNode;
import 'package:markdown_engine_flutter/markdown_engine_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:siren/app_state.dart';
import 'package:siren/outline_view.dart';
import 'package:siren/rendered_view.dart';
import 'package:siren/theme.dart';

import 'support/siren_harness.dart';

/// A list of 80 items, far longer than the screen, under a link to a heading
/// in its 75th item. Item 40 holds a code block, which Siren draws itself,
/// and item 75 a heading; each holds `needle`.
String _item(int n) => switch (n) {
  40 => '- Item 40 holds code:\n\n  ```text\n  code needle\n  ```',
  75 => '- ### Deep step\n\n  The deep needle item.',
  _ => '- Item $n of the long list.',
};

final String _source =
    '# Steps\n\n'
    'Jump to [the deep step](#deep-step).\n\n'
    '${List<String>.generate(80, (i) => _item(i + 1)).join('\n')}\n\n'
    'After the list.\n';

/// Siren's features over a long list in the rendered view, which builds a
/// top-level list of [MarkdownRenderOptions.virtualizedListMinItems] or more
/// items item by item, as they scroll in. Each test first checks that the
/// part of the list it reaches is not built, so it reaches an item the view
/// builds on demand.
void main() {
  late Directory tempDir;
  late String filePath;
  late AppState appState;

  Future<MarkdownController> pumpLongList(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(1000, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      tempDir = Directory.systemTemp.createTempSync('siren_long_list_');
      filePath = p.canonicalize(p.join(tempDir.path, 'steps.md'));
      File(filePath).writeAsStringSync(_source);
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
            body: Row(
              children: [
                const SizedBox(width: 240, child: OutlineView()),
                Expanded(child: RenderedView(filePath: filePath)),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The outline parses on its own reader.
    for (
      var i = 0;
      i < 100 &&
          find
              .descendant(
                of: find.byType(OutlineView),
                matching: find.text('Deep step'),
              )
              .evaluate()
              .isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }

    final view = tester.widget<MarkdownView>(find.byType(MarkdownView));
    expect(view.renderOptions.virtualizeContainerItems, isTrue);
    final controller = view.controller!;
    final list = controller.document.blocks.whereType<ListNode>().single;
    expect(
      list.items.length,
      greaterThanOrEqualTo(MarkdownRenderOptions.virtualizedListMinItems),
    );
    return controller;
  }

  // The text widgets of the rendered view holding [wanted]: the engine draws
  // its text in Text widgets, Siren's code blocks in a RichText.
  Finder inView(String wanted) => find.descendant(
    of: find.byType(RenderedView),
    matching: find.byWidgetPredicate(
      (w) => switch (w) {
        Text(:final data?) => data.contains(wanted),
        Text(:final textSpan?) => textSpan.toPlainText().contains(wanted),
        RichText(:final text) => text.toPlainText().contains(wanted),
        _ => false,
      },
      skipOffstage: false,
    ),
  );

  Rect viewport(WidgetTester tester) => tester.getRect(
    find.descendant(
      of: find.byType(RenderedView),
      matching: find.byType(Scrollable),
    ),
  );

  // Whether [text] is drawn inside the rendered view's viewport.
  bool onScreen(WidgetTester tester, String text) {
    final shown = viewport(tester);
    return inView(text).evaluate().any((element) {
      final box = element.renderObject! as RenderBox;
      final rect = box.localToGlobal(Offset.zero) & box.size;
      return rect.top >= shown.top && rect.top < shown.bottom;
    });
  }

  // Reddens when the rendered view builds the long list whole
  // (virtualizeContainerItems: false): the deep step is built before any jump.
  testWidgets('the rendered view builds a long list as it scrolls in', (
    WidgetTester tester,
  ) async {
    await pumpLongList(tester);
    expect(inView('Item 1 of the long list.'), findsOneWidget);
    expect(inView('Deep step'), findsNothing);
    expect(inView('After the list.'), findsNothing);
  });

  // Pins what ACCESSIBILITY.md says. Reddens when the long list is built
  // whole: its items are read as one node.
  testWidgets('VoiceOver reads each item of a long list as its own node', (
    WidgetTester tester,
  ) async {
    final handle = tester.ensureSemantics();
    await pumpLongList(tester);
    for (final n in <int>[1, 2]) {
      final text = 'Item $n of the long list.';
      expect(tester.getSemantics(inView(text)).label, text);
    }
    handle.dispose();
  });

  // Reddens when a code block in an item the view builds on reveal paints
  // no find range (the code block view reading the ranges only when they
  // change, not when it mounts), or when the reveal leaves the item unbuilt.
  testWidgets(
    'Find in File counts, reveals and paints matches in unbuilt items',
    (WidgetTester tester) async {
      final controller = await pumpLongList(tester);
      expect(inView('code needle'), findsNothing);

      appState.showFindInFile();
      appState.setFindInFileQuery('needle');
      await tester.pumpAndSettle();

      expect(appState.findInFileMatchCount, 2);
      expect(appState.findInFileActiveMatchIndex, 0);
      final codeText = find.byWidgetPredicate(
        (w) =>
            w.key is ValueKey<String> &&
            (w.key! as ValueKey<String>).value.startsWith('code-block-text-'),
      );
      expect(codeText, findsOneWidget);
      expect(onScreen(tester, 'code needle'), isTrue);
      final painted = <(String, Color?)>[];
      paragraphsIn(codeText).single.text.visitChildren((span) {
        if (span is TextSpan &&
            span.text != null &&
            span.style?.backgroundColor != null) {
          painted.add((span.text!, span.style!.backgroundColor));
        }
        return true;
      });
      expect(painted, <(String, Color?)>[
        ('needle', SirenTheme.currentFindMatchColor),
      ]);

      appState.nextFindMatch();
      await tester.pumpAndSettle();
      expect(onScreen(tester, 'The deep needle item.'), isTrue);
      final highlights = controller.highlights.value;
      expect(highlights.matches, hasLength(2));
      expect(highlights.current, highlights.matches.last);
    },
  );

  // Reddens when the Outline row or the fragment link stops at the built
  // part of the list (the deep step stays off screen).
  testWidgets('the Outline and a fragment link reach a heading in an unbuilt '
      'item', (WidgetTester tester) async {
    await pumpLongList(tester);
    expect(inView('Deep step'), findsNothing);

    await tester.tap(
      find.descendant(
        of: find.byType(OutlineView),
        matching: find.text('Deep step'),
      ),
    );
    await tester.pumpAndSettle();
    expect(onScreen(tester, 'Deep step'), isTrue);

    final scrollable = tester.state<ScrollableState>(
      find.descendant(
        of: find.byType(RenderedView),
        matching: find.byType(Scrollable),
      ),
    );
    scrollable.position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(onScreen(tester, 'Deep step'), isFalse);

    await tester.tapOnText(find.textRange.ofSubstring('the deep step'));
    await tester.pumpAndSettle();
    expect(onScreen(tester, 'Deep step'), isTrue);
  });

  // A Global Search result jumps by line. Reddens when the line jump stops
  // at the built part of the list.
  testWidgets('a line jump reaches an unbuilt item', (
    WidgetTester tester,
  ) async {
    await pumpLongList(tester);
    expect(inView('Item 70 of the long list.'), findsNothing);
    final line =
        _source
            .split('\n')
            .indexWhere((l) => l == '- Item 70 of the long list.') +
        1;

    appState.scrollTo(line, '');
    await tester.pumpAndSettle();
    expect(onScreen(tester, 'Item 70 of the long list.'), isTrue);
  });

  // Reddens when Select All copies only the items the view has built: the
  // copy ends before item 80 and the paragraph after the list.
  testWidgets('Select All copies every item of a long list', (
    WidgetTester tester,
  ) async {
    final copiedTexts = <String>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(SystemChannels.platform, (call) async {
          if (call.method == 'Clipboard.setData') {
            final args = call.arguments as Map<dynamic, dynamic>;
            copiedTexts.add(args['text'] as String);
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null);
    });

    await pumpLongList(tester);
    expect(inView('Item 80 of the long list.'), findsNothing);

    await tester.tapAt(tester.getCenter(find.byType(MarkdownView)));
    await tester.pump();
    await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
    await tester.pumpAndSettle();

    expect(copiedTexts, isNotEmpty);
    final copied = copiedTexts.last;
    final items = <String>[
      for (var n = 1; n <= 80; n++)
        if (n != 40 && n != 75) 'Item $n of the long list.',
    ];
    var at = 0;
    for (final text in <String>[
      'Steps',
      'Jump to the deep step.',
      ...items.take(39),
      'Item 40 holds code:',
      'code needle',
      ...items.skip(39).take(34),
      'Deep step',
      'The deep needle item.',
      ...items.skip(73),
      'After the list.',
    ]) {
      final found = copied.indexOf(text, at);
      expect(found, greaterThanOrEqualTo(0), reason: '"$text" in order');
      at = found + text.length;
    }
  }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
}
