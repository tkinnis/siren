import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show SemanticsNode;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_engine_flutter/markdown_engine_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:siren/app_state.dart';
import 'package:siren/code_palette.dart';
import 'package:siren/image_zoom_dialog.dart';
import 'package:siren/outline_view.dart';
import 'package:siren/rendered_view.dart';
import 'package:siren/siren_image_builder.dart';
import 'package:siren/siren_image_fetcher.dart';
import 'package:siren/siren_markdown_options.dart';
import 'package:siren/theme.dart';
import 'package:vector_graphics/vector_graphics_compat.dart';

import 'support/siren_harness.dart';

TapGestureRecognizer? _findTapRecognizer(
  InlineSpan span,
  String targetText, [
  TapGestureRecognizer? inheritedRecognizer,
]) {
  TapGestureRecognizer? currentRecognizer = inheritedRecognizer;
  if (span is TextSpan) {
    if (span.recognizer is TapGestureRecognizer) {
      currentRecognizer = span.recognizer as TapGestureRecognizer;
    }
    if (span.text != null && span.text!.contains(targetText)) {
      return currentRecognizer;
    }
    if (span.children != null) {
      for (final child in span.children!) {
        final rec = _findTapRecognizer(child, targetText, currentRecognizer);
        if (rec != null) return rec;
      }
    }
  }
  return null;
}

class TestAppState extends ChangeNotifier implements AppState {
  @override
  String currentContent = '';

  @override
  double fontSize = 14.0;

  @override
  bool showFrontmatter = true;

  @override
  String? currentFilePath = 'test.md';

  @override
  String? explorerRootPath;

  String? lastOpenedFile;
  final List<({int lineNumber, String text})> recordedScrollCalls = [];

  @override
  void setShowFrontmatter(bool show) {
    showFrontmatter = show;
    notifyListeners();
  }

  final StreamController<({int lineNumber, String text})> _navController =
      StreamController.broadcast();

  @override
  Stream<({int lineNumber, String text})> get navigationStream =>
      _navController.stream;

  @override
  void scrollTo(int lineNumber, String text) {
    final target = (lineNumber: lineNumber, text: text);
    recordedScrollCalls.add(target);
    _navController.add(target);
  }

  @override
  Future<void> openFile(String filePath, {bool inNewTab = true}) async {
    lastOpenedFile = filePath;
    notifyListeners();
  }

  @override
  double getScrollOffset(String path) => 0.0;

  @override
  void setScrollOffset(String path, double offset) {}

  @override
  String getFileContent(String path) => currentContent;

  @override
  SirenImageFetcher imageFetcher = FixtureImageFetcher({});

  @override
  void attachRenderedFindTarget(
    String filePath,
    MarkdownController controller,
  ) {}

  @override
  void detachRenderedFindTarget(
    String filePath,
    MarkdownController controller,
  ) {}

  @override
  void setContent(String content) {
    currentContent = content;
    notifyListeners();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  setUp(() {
    MarkdownBuiltInRenderers.clearCaches();
  });

  group('RenderedView Feature & Extension Integration', () {
    testWidgets(
      'renders Alerts, LaTeX math, Mermaid diagrams, syntax highlighting, tables, HTML, and theme switching',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.runAsync(MarkdownBuiltInRenderers.warmUp);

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

        const markdownData = '''# Siren Markdown Feature Verification

> [!NOTE]
> This is a **Note** alert.

> [!TIP]
> This is a **Tip** alert.

> [!IMPORTANT]
> This is an **Important** alert.

> [!WARNING]
> This is a **Warning** alert.

> [!CAUTION]
> This is a **Caution** alert.

Inline math: \$E = mc^2\$.

\$\$
\\int_{-\\infty}^{\\infty} e^{-x^2} dx = \\sqrt{\\pi}
\$\$

```mermaid
flowchart LR
  A[Input] --> B[Output]
```

To emphasize specific text, use ==highlighting==, H~2~O, and mc^2^.

```dart
void main() {
  print('Hello, Siren!');
}
```

| Name | Role | Location |
| :--- | :---: | ---: |
| Alice | Dev | NY |

Press <kbd>Cmd</kbd> + <kbd>P</kbd> with <abbr title="GitHub Flavored Markdown">GFM</abbr>.

<details>
  <summary>Expandable Section</summary>

  Revealed details body content.
</details>

<dl>
  <dt>Ripgrep</dt>
  <dd>Fast workspace search engine</dd>
</dl>
''';

        final appState = TestAppState()..currentContent = markdownData;

        await tester.pumpWidget(
          MaterialApp(
            theme: SirenTheme.light,
            home: ChangeNotifierProvider<AppState>.value(
              value: appState,
              child: const Scaffold(body: RenderedView(filePath: 'test.md')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);

        expect(
          find.textContaining('Siren Markdown Feature Verification'),
          findsWidgets,
        );
        expect(find.text('Note'), findsAtLeastNWidgets(1));
        expect(find.text('Tip'), findsAtLeastNWidgets(1));
        expect(find.text('Important'), findsAtLeastNWidgets(1));
        expect(find.text('Warning'), findsAtLeastNWidgets(1));
        expect(find.text('Caution'), findsAtLeastNWidgets(1));

        // LaTeX + Mermaid coexistence
        expect(
          find.byWidgetPredicate((w) => w.runtimeType.toString() == 'TexMath'),
          findsNWidgets(2),
        );
        expect(
          MarkdownBuiltInRenderers.mathLayoutCount,
          greaterThanOrEqualTo(2),
        );
        expect(find.byType(VectorGraphic), findsOneWidget);

        // Highlighting, syntax-highlighted code block & Copy button
        expect(find.textContaining('highlighting'), findsOneWidget);
        final codeText = find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key! as ValueKey<String>).value.startsWith('code-block-text-'),
        );
        expect(codeText, findsOneWidget);
        expect(
          paragraphsIn(codeText).single.text.toPlainText(),
          "void main() {\n  print('Hello, Siren!');\n}",
        );
        final keywordColor = highlightTheme(Brightness.light)['keyword']?.color;
        expect(keywordColor, isNotNull);
        expect(drawnStyle(codeText, 'void').color, keywordColor);
        expect(find.text('DART'), findsOneWidget);
        await tester.tap(find.text('Copy'));
        await tester.pump();
        expect(copiedTexts, <String>[
          "void main() {\n  print('Hello, Siren!');\n}",
        ]);

        // Table & embedded HTML (<kbd>, <abbr>, <details>, <dl>)
        expect(find.textContaining('Alice'), findsOneWidget);

        final scrollableFinder = find
            .descendant(
              of: find.byType(RenderedView),
              matching: find.byType(Scrollable),
            )
            .first;
        await tester.scrollUntilVisible(
          find.text('Cmd'),
          250.0,
          scrollable: scrollableFinder,
        );
        await tester.pumpAndSettle();

        expect(find.text('Cmd'), findsOneWidget);
        expect(find.textContaining('GFM'), findsOneWidget);
        expect(find.text('Expandable Section'), findsOneWidget);
        expect(
          find.textContaining('Revealed details body content.'),
          findsNothing,
        );
        await tester.tap(find.text('Expandable Section'));
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Revealed details body content.'),
          findsOneWidget,
        );
        await tester.scrollUntilVisible(
          find.textContaining('Fast workspace search engine'),
          200.0,
          scrollable: scrollableFinder,
        );
        await tester.pumpAndSettle();
        expect(
          find.textContaining('Fast workspace search engine'),
          findsOneWidget,
        );

        // Switch to Dark theme cleanly
        tester.state<ScrollableState>(scrollableFinder).position.jumpTo(0.0);
        await tester.pumpWidget(
          MaterialApp(
            theme: SirenTheme.dark,
            home: ChangeNotifierProvider<AppState>.value(
              value: appState,
              child: const Scaffold(body: RenderedView(filePath: 'test.md')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.takeException(), isNull);
        expect(find.byType(VectorGraphic), findsOneWidget);
      },
    );

    testWidgets(
      'supports YAML frontmatter toggle, GFM footnotes, and #anchor scrolling',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1000, 500));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final filler = List<String>.generate(
          25,
          (i) => 'Paragraph $i with filler text for scroll testing.',
        ).join('\n\n');

        final markdownData =
            '''---
title: Architecture Spec
author: Siren Team
tags: [flutter, markdown]
---

# Overview

Jump to [Target Section](#target-section) or read footnote[^1].

$filler

## Target Section

Reached target section!

[^1]: Footnote explanation text.
''';

        final appState = TestAppState()..currentContent = markdownData;

        await tester.pumpWidget(
          MaterialApp(
            theme: SirenTheme.light,
            home: ChangeNotifierProvider<AppState>.value(
              value: appState,
              child: const Scaffold(body: RenderedView(filePath: 'spec.md')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.textContaining('Frontmatter'), findsOneWidget);
        expect(find.textContaining('Architecture Spec'), findsOneWidget);
        expect(find.textContaining('flutter'), findsWidgets);
        expect(find.textContaining('markdown'), findsWidgets);
        expect(find.textContaining('[1]'), findsWidgets);

        final scrollable = tester.state<ScrollableState>(
          find.descendant(
            of: find.byType(RenderedView),
            matching: find.byType(Scrollable),
          ),
        );
        expect(scrollable.position.pixels, equals(0.0));

        // Trigger #target-section link
        final linkFinder = find.textContaining(
          'Target Section',
          findRichText: true,
        );
        final linkRichText = tester.widget<RichText>(linkFinder.first);
        final recognizer = _findTapRecognizer(
          linkRichText.text,
          'Target Section',
        );
        expect(recognizer, isNotNull);
        recognizer!.onTap?.call();
        await tester.pumpAndSettle();

        expect(scrollable.position.pixels, greaterThan(0.0));

        // Toggling showFrontmatter off hides the frontmatter card
        appState.setShowFrontmatter(false);
        await tester.pumpAndSettle();
        expect(find.textContaining('Architecture Spec'), findsNothing);
      },
    );
  });

  group('Rendered copy', () {
    // Reddens when RenderedView drops
    // `MarkdownRenderOptions(copyTextStyle: MarkdownTextStyle.rendered)`:
    // Select All then copies the source-style text, with the soft break as a
    // newline.
    testWidgets('Select All copies the text as it reads on screen', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1000, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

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

      const markdownData = '''# Copy Test

First line of a paragraph
continues on the next line.

Energy \$E = mc^2\$ in LaTeX.

- [x] Done task
- Plain item
''';
      final appState = TestAppState()..currentContent = markdownData;

      await tester.pumpWidget(
        MaterialApp(
          theme: SirenTheme.light,
          home: ChangeNotifierProvider<AppState>.value(
            value: appState,
            child: const Scaffold(body: RenderedView(filePath: 'copy.md')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tapAt(tester.getCenter(find.byType(MarkdownView)));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
      await tester.pumpAndSettle();

      expect(copiedTexts, isNotEmpty);
      expect(
        copiedTexts.last,
        'Copy Test\n\n'
        'First line of a paragraph continues on the next line.\n\n'
        'Energy E = mc^2 in LaTeX.\n\n'
        'Done task\nPlain item',
      );
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

    // Pins what docs/features.md says: an HTML block copies as the text it
    // draws, as a browser copies it. Reddens when SirenMarkdownOptions draws
    // raw HTML as written (resolveHtml: false): the block copies as its
    // markup.
    testWidgets('Select All copies an HTML block as the text it draws', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1000, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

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

      final appState = TestAppState()
        ..currentContent =
            '<p align="center">\n  <strong>Centred text</strong>\n</p>\n';

      await tester.pumpWidget(
        MaterialApp(
          theme: SirenTheme.light,
          home: ChangeNotifierProvider<AppState>.value(
            value: appState,
            child: const Scaffold(body: RenderedView(filePath: 'html.md')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tapAt(tester.getCenter(find.byType(MarkdownView)));
      await tester.pump();
      await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyA);
      await tester.sendKeyEvent(LogicalKeyboardKey.keyC);
      await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
      await tester.pumpAndSettle();

      expect(copiedTexts, isNotEmpty);
      expect(copiedTexts.last, 'Centred text');
    }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));
  });

  group('SirenMarkdownOptions in the views', () {
    // Reddens when RenderedView or OutlineView parses with anything other
    // than SirenMarkdownOptions.options: the view's options differ, the
    // `<abbr>` tooltip goes (GitHub's tag set, MarkdownHtmlTagSet.github, or
    // MarkdownOptions.github() as it stands), or the outline hands out the
    // engine slug `strasse` instead of GitHub's `straße`.
    testWidgets(
      'RenderedView and OutlineView parse with SirenMarkdownOptions.options',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        const markdownData = '''# Options

<abbr title="GitHub Flavored Markdown">GFM</abbr> tooltip.

## Straße
''';
        final appState = TestAppState()..currentContent = markdownData;

        await tester.pumpWidget(
          MaterialApp(
            theme: SirenTheme.light,
            home: ChangeNotifierProvider<AppState>.value(
              value: appState,
              child: const Scaffold(
                body: Row(
                  children: [
                    SizedBox(width: 240, child: OutlineView()),
                    Expanded(child: RenderedView(filePath: 'options.md')),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          tester.widget<MarkdownView>(find.byType(MarkdownView)).options,
          same(SirenMarkdownOptions.options),
        );
        // The abbreviation starts its paragraph, so a pointer just inside the
        // paragraph is over it.
        final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
        addTearDown(mouse.removePointer);
        await mouse.addPointer(location: Offset.zero);
        final abbreviation = find.descendant(
          of: find.byType(RenderedView),
          matching: find.textContaining('GFM'),
        );
        await mouse.moveTo(
          tester.getTopLeft(abbreviation) + const Offset(6, 8),
        );
        await tester.pumpAndSettle();
        expect(find.text('GitHub Flavored Markdown'), findsOneWidget);
        await mouse.moveTo(Offset.zero);
        await tester.pumpAndSettle();
        expect(find.text('GitHub Flavored Markdown'), findsNothing);

        await tester.tap(
          find.descendant(
            of: find.byType(OutlineView),
            matching: find.text('Straße'),
          ),
        );
        await tester.pumpAndSettle();
        expect(appState.recordedScrollCalls.last.text, equals('straße'));
      },
    );

    // Reddens when mathSyntax is MarkdownMathSyntax.engine (the ```math
    // fence draws as a code block: two TexMath widgets) or
    // MarkdownMathSyntax.github (`\(x\)` draws as the text "(x)").
    testWidgets(r'RenderedView draws \(x\), $y$ and a ```math fence as math', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      await tester.runAsync(MarkdownBuiltInRenderers.warmUp);

      final appState = TestAppState()
        ..currentContent = 'Inline \\(x\\) and \$y\$.\n\n```math\nz\n```\n';

      await tester.pumpWidget(
        MaterialApp(
          theme: SirenTheme.light,
          home: ChangeNotifierProvider<AppState>.value(
            value: appState,
            child: const Scaffold(body: RenderedView(filePath: 'math.md')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(tester.takeException(), isNull);
      expect(
        find.byWidgetPredicate((w) => w.runtimeType.toString() == 'TexMath'),
        findsNWidgets(3),
      );
      expect(find.textContaining('(x)'), findsNothing);
    });

    // Reddens when emojiSet is MarkdownEmojiSet.gemoji (`:check_mark:` stays
    // typed) or MarkdownEmojiSet.compact (`:smiley:` stays typed).
    testWidgets('RenderedView expands gemoji and the compact-only shortcodes', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final appState = TestAppState()
        ..currentContent = 'Done :check_mark: :rocket: :smiley:\n';

      await tester.pumpWidget(
        MaterialApp(
          theme: SirenTheme.light,
          home: ChangeNotifierProvider<AppState>.value(
            value: appState,
            child: const Scaffold(body: RenderedView(filePath: 'emoji.md')),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(
        find.textContaining('Done ✔️ \u{1F680} \u{1F603}'),
        findsOneWidget,
      );
    });
  });

  group('Local Link Navigation', () {
    testWidgets(
      'relative links including inline code open local files and fallback to explorerRootPath',
      (WidgetTester tester) async {
        final tempDir = Directory.systemTemp.createTempSync('siren_link_test_');
        addTearDown(() {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });

        final targetFile = File(p.join(tempDir.path, 'docs', 'architecture.md'))
          ..createSync(recursive: true)
          ..writeAsStringSync('# Architecture Documentation');
        final sourceInRoot = p.join(tempDir.path, 'README.md');
        final sourceInSubfolder = File(
          p.join(tempDir.path, 'guides', 'intro.md'),
        )..createSync(recursive: true);

        const markdownData =
            '- [`docs/architecture.md`](docs/architecture.md) — system overview';

        final appState = TestAppState()..currentContent = markdownData;

        // 1. Relative to document directory
        await tester.pumpWidget(
          MaterialApp(
            theme: SirenTheme.light,
            home: ChangeNotifierProvider<AppState>.value(
              value: appState,
              child: Scaffold(body: RenderedView(filePath: sourceInRoot)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final linkFinder = find.textContaining(
          'docs/architecture.md',
          findRichText: true,
        );
        expect(linkFinder, findsOneWidget);
        final recognizer = _findTapRecognizer(
          tester.widget<RichText>(linkFinder).text,
          'docs/architecture.md',
        );
        expect(recognizer, isNotNull);
        recognizer!.onTap?.call();
        await tester.pumpAndSettle();
        expect(appState.lastOpenedFile, equals(targetFile.path));

        // 2. Fallback to explorerRootPath from nested guides/intro.md
        appState
          ..lastOpenedFile = null
          ..explorerRootPath = tempDir.path;

        await tester.pumpWidget(
          MaterialApp(
            theme: SirenTheme.light,
            home: ChangeNotifierProvider<AppState>.value(
              value: appState,
              child: Scaffold(
                body: RenderedView(filePath: sourceInSubfolder.path),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final nestedLinkFinder = find.textContaining(
          'docs/architecture.md',
          findRichText: true,
        );
        final nestedRecognizer = _findTapRecognizer(
          tester.widget<RichText>(nestedLinkFinder).text,
          'docs/architecture.md',
        );
        expect(nestedRecognizer, isNotNull);
        nestedRecognizer!.onTap?.call();
        await tester.pumpAndSettle();
        expect(appState.lastOpenedFile, equals(targetFile.path));
      },
    );
  });

  group('SirenImageBuilder, Relative Images, SVGs & ImageZoomDialog', () {
    testWidgets(
      'resolves local raster images, enforces link-vs-lightbox rule, handles local SVGs, and switches <picture> dark/light',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 900));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final tempDir = Directory.systemTemp.createTempSync('siren_img_test_');
        addTearDown(() {
          if (tempDir.existsSync()) {
            tempDir.deleteSync(recursive: true);
          }
        });

        final linkedTarget = File(p.join(tempDir.path, 'docs', 'target.md'))
          ..createSync(recursive: true)
          ..writeAsStringSync('# Target');
        final pngBytes = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        );
        final localPng = File(p.join(tempDir.path, 'sample.png'))
          ..writeAsBytesSync(pngBytes);
        final localSvg = File(p.join(tempDir.path, 'badge.svg'))
          ..writeAsStringSync(
            '<svg xmlns="http://www.w3.org/2000/svg" width="40" height="20" viewBox="0 0 40 20"><rect width="40" height="20" fill="#00a080"/></svg>',
          );

        const markdownData = '''
<img src="sample.png" alt="Plain Local" width="48" height="48" />

<p><a href="docs/target.md"><img src="sample.png" alt="Linked Local" width="48" height="48" /></a></p>

[![Linked Markdown](sample.png)](docs/target.md)

![Local Vector](badge.svg)

![Missing Image](missing_image.png)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="https://docs.flutter.dev/logo_dark.png">
  <img alt="Flutter" src="https://docs.flutter.dev/logo.png">
</picture>
''';

        final appState = TestAppState()
          ..currentContent = markdownData
          ..explorerRootPath = tempDir.path;

        await tester.pumpWidget(
          MaterialApp(
            theme: SirenTheme.light,
            home: ChangeNotifierProvider<AppState>.value(
              value: appState,
              child: Scaffold(
                body: RenderedView(filePath: p.join(tempDir.path, 'README.md')),
              ),
            ),
          ),
        );
        // An image without a size in the source has no size, and takes no tap,
        // until it is decoded.
        await pumpUntilImagesShow(tester, count: 4);

        expect(localPng.existsSync(), isTrue);
        expect(localSvg.existsSync(), isTrue);
        expect(find.byType(Image), findsNWidgets(3));
        expect(find.byType(VectorGraphic), findsOneWidget);
        expect(find.textContaining('Missing Image'), findsOneWidget);
        expect(
          find.byKey(
            const ValueKey<String>(
              'network_image_https://docs.flutter.dev/logo.png',
            ),
          ),
          findsOneWidget,
        );

        // 1. Tapping SVG does NOT open ImageZoomDialog
        await tester.tap(find.byType(VectorGraphic));
        await tester.pumpAndSettle();
        expect(find.byType(ImageZoomDialog), findsNothing);

        // 2. Tapping linked HTML raster image navigates link instead of opening lightbox
        await tester.tap(find.byType(Image).at(1));
        await tester.pumpAndSettle();
        expect(find.byType(ImageZoomDialog), findsNothing);
        expect(appState.lastOpenedFile, equals(linkedTarget.path));

        // 3. Tapping linked Markdown raster image navigates link instead of opening lightbox
        appState.lastOpenedFile = null;
        await tester.tap(
          find
              .ancestor(
                of: find.byType(Image).at(2),
                matching: find.byType(GestureDetector),
              )
              .first,
        );
        await tester.pumpAndSettle();
        expect(find.byType(ImageZoomDialog), findsNothing);
        expect(appState.lastOpenedFile, equals(linkedTarget.path));

        // 4. Tapping unlinked local raster image opens ImageZoomDialog
        await tester.tap(find.byType(Image).at(0));
        await tester.pumpAndSettle();
        expect(find.byType(ImageZoomDialog), findsOneWidget);

        await tester.tap(find.byKey(const Key('image_zoom_close_button')));
        await tester.pumpAndSettle();
        expect(find.byType(ImageZoomDialog), findsNothing);

        // 5. Switching to Dark theme selects <picture> dark source
        await tester.pumpWidget(
          MaterialApp(
            theme: SirenTheme.dark,
            home: ChangeNotifierProvider<AppState>.value(
              value: appState,
              child: Scaffold(
                body: RenderedView(filePath: p.join(tempDir.path, 'README.md')),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(
          find.byKey(
            const ValueKey<String>(
              'network_image_https://docs.flutter.dev/logo_dark.png',
            ),
          ),
          findsOneWidget,
        );
      },
    );

    testWidgets(
      'resolves ../assets/images/app_icon.png and repo-root assets/images/app_icon.png from docs/ subfolder',
      (WidgetTester tester) async {
        const markdownData = '''<p align="center">
  <img src="../assets/images/app_icon.png" alt="Siren Logo" width="72" height="72" />
</p>

<p align="center">
  <img src="assets/images/app_icon.png" alt="Siren Root Logo" width="72" height="72" />
</p>''';

        final docsDir = p.join(Directory.current.path, 'docs');
        final docFile = p.join(docsDir, 'markdown-guide.md');
        final appState = TestAppState()
          ..currentContent = markdownData
          ..explorerRootPath = docsDir;

        await tester.pumpWidget(
          MaterialApp(
            theme: SirenTheme.light,
            home: ChangeNotifierProvider<AppState>.value(
              value: appState,
              child: Scaffold(body: RenderedView(filePath: docFile)),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.byType(Image), findsNWidgets(2));
      },
    );

    // Reddens when SirenImageBuilder draws an image the engine refuses
    // (dropping its `request.refusal` check): Siren's broken-image fallback
    // replaces the engine's "Disallowed URL scheme" placeholder.
    testWidgets(
      'an image refused by the image policy keeps the engine placeholder',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final appState = TestAppState()
          ..currentContent = '![Blocked Image](ftp://example.com/image.png)\n';

        await tester.pumpWidget(
          MaterialApp(
            theme: SirenTheme.light,
            home: ChangeNotifierProvider<AppState>.value(
              value: appState,
              child: const Scaffold(body: RenderedView(filePath: 'images.md')),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Disallowed URL scheme'), findsOneWidget);
        expect(find.text('Blocked Image'), findsOneWidget);
      },
    );

    // Reddens when SirenImageBuilder loads from MarkdownImageRequest
    // .destination, which the engine strips of every space ("assets/my
    // shot.png" becomes "assets/myshot.png"), instead of the node's own
    // destination: both images fall back to their alt text.
    testWidgets('resolves a local image whose path holds a space', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final tempDir = Directory.systemTemp.createTempSync('siren_img_space_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      final pngBytes = base64Decode(
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
      );
      File(p.join(tempDir.path, 'assets', 'my shot.png'))
        ..createSync(recursive: true)
        ..writeAsBytesSync(pngBytes);

      final appState = TestAppState()
        ..currentContent =
            '![Spaced Markdown](<assets/my shot.png>)\n\n'
            '<img src="assets/my shot.png" alt="Spaced Html" width="24" height="24" />\n';

      await tester.pumpWidget(
        MaterialApp(
          theme: SirenTheme.light,
          home: ChangeNotifierProvider<AppState>.value(
            value: appState,
            child: Scaffold(
              body: RenderedView(filePath: p.join(tempDir.path, 'README.md')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byType(Image), findsNWidgets(2));
      expect(find.text('Spaced Markdown'), findsNothing);
      expect(find.text('Spaced Html'), findsNothing);

      await tester.tap(find.byType(Image).last);
      await tester.pumpAndSettle();
      expect(find.byType(ImageZoomDialog), findsOneWidget);
    });

    // Reddens when SirenImageBuilder.build returns its image without
    // sizeMarkdownImage (the 50% image takes no share of the width).
    testWidgets(
      'a builder-drawn image with width="50%" is half the content width',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final tempDir = Directory.systemTemp.createTempSync('siren_img_pct_');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        File(p.join(tempDir.path, 'sample.png')).writeAsBytesSync(
          base64Decode(
            'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
          ),
        );
        final builder = SirenImageBuilder(
          basePath: tempDir.path,
          explorerRootPath: null,
          fetcher: FixtureImageFetcher({}),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: SirenTheme.light,
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 800,
                  height: 600,
                  child: MarkdownView(
                    '<img src="sample.png" alt="Full" width="100%" />\n\n'
                    '<img src="sample.png" alt="Half" width="50%" height="30" />\n\n'
                    '<img src="sample.png" alt="Fixed" width="48" height="48" />\n',
                    options: SirenMarkdownOptions.options,
                    padding: EdgeInsets.zero,
                    delegates: MarkdownBuilderDelegates(
                      imagePolicy: MarkdownImagePolicy.load,
                      imageRequestBuilder: builder.build,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        Finder image(String alt) => find.byWidgetPredicate(
          (Widget w) => w is Image && w.semanticLabel == alt,
        );
        final double full = tester.getSize(image('Full')).width;
        expect(full, 800);
        expect(tester.getSize(image('Half')).width, full / 2);
        expect(tester.widget<Image>(image('Half')).height, isNull);
        expect(tester.getSize(image('Fixed')).width, 48);
      },
    );

    // The loader compiles the SVG and lays its graphic out at the SVG's own
    // size, scaled into the image's box.
    //
    // Reddens when the loader gives the vector graphic the SVG's natural
    // logical size under a percentage width: the half-width badge keeps its
    // 20-pixel height and draws 120x20 inside the share instead of growing
    // to the share's width at its 6:1 aspect ratio.
    testWidgets(
      'a loader-drawn SVG with width="50%" is half the content width at its '
      'aspect ratio',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final tempDir = Directory.systemTemp.createTempSync('siren_svg_pct_');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        File(p.join(tempDir.path, 'badge.svg')).writeAsStringSync(
          '<svg xmlns="http://www.w3.org/2000/svg" width="120" height="20" '
          'viewBox="0 0 120 20"><rect width="120" height="20" '
          'fill="#4c1"/></svg>',
        );
        final builder = SirenImageBuilder(
          basePath: tempDir.path,
          explorerRootPath: null,
          fetcher: FixtureImageFetcher({}),
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: SirenTheme.light,
            home: Scaffold(
              body: Align(
                alignment: Alignment.topLeft,
                child: SizedBox(
                  width: 800,
                  height: 600,
                  child: MarkdownView(
                    '<img src="badge.svg" alt="Half" width="50%" />\n\n'
                    '<img src="badge.svg" alt="Fixed" width="60" />\n',
                    options: SirenMarkdownOptions.options,
                    padding: EdgeInsets.zero,
                    delegates: MarkdownBuilderDelegates(
                      imagePolicy: MarkdownImagePolicy.load,
                      imageRequestBuilder: builder.build,
                    ),
                  ),
                ),
              ),
            ),
          ),
        );

        Finder svg(String alt) => find.byWidgetPredicate(
          (Widget w) => w is VectorGraphic && w.semanticsLabel == alt,
        );
        await pumpUntilImagesShow(tester, count: 2);

        final Size half = tester.getRect(svg('Half')).size;
        expect(half.width, 400);
        expect(half.height, closeTo(400 / 6, 0.01));
        expect(tester.getRect(svg('Fixed')).size, const Size(60, 10));
      },
    );

    // Reddens when SirenImageBuilder.build returns its image without
    // sizeMarkdownImage: the image draws at its natural one-pixel width.
    testWidgets('an image with an absolute width keeps its pixels', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final tempDir = Directory.systemTemp.createTempSync('siren_img_px_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      File(p.join(tempDir.path, 'sample.png')).writeAsBytesSync(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        ),
      );
      final appState = TestAppState()
        ..currentContent =
            '<img src="sample.png" alt="Html" width="48" height="24" />\n\n'
            '<p align="center"><img src="sample.png" alt="Centered" width="72" /></p>\n';

      await tester.pumpWidget(
        MaterialApp(
          theme: SirenTheme.light,
          home: ChangeNotifierProvider<AppState>.value(
            value: appState,
            child: Scaffold(
              body: RenderedView(filePath: p.join(tempDir.path, 'README.md')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Finder image(String alt) => find.byWidgetPredicate(
        (Widget w) => w is Image && w.semanticLabel == alt,
      );
      expect(tester.getSize(image('Html')), const Size(48, 24));
      expect(tester.getSize(image('Centered')).width, 72);
    });

    // Pins what docs/markdown-guide.md says: in the rendered view an
    // `<img width="20%">` takes a fifth of the content width at its aspect
    // ratio, a pixel `height` beside a percentage is the most the image
    // grows to, and `<center>` centres it.
    //
    // Reddens when SirenMarkdownOptions draws raw HTML as written
    // (resolveHtml: false: the percentage is ignored, the first image takes
    // its 30-pixel height and the others their natural one pixel), or when htmlTagSet is MarkdownHtmlTagSet.github (`<center>`
    // resolves unaligned: the centred image sits at the left edge).
    testWidgets('a percentage width in the rendered view takes its share', (
      WidgetTester tester,
    ) async {
      await tester.binding.setSurfaceSize(const Size(1280, 600));
      addTearDown(() => tester.binding.setSurfaceSize(null));

      final tempDir = Directory.systemTemp.createTempSync('siren_img_share_');
      addTearDown(() => tempDir.deleteSync(recursive: true));
      File(p.join(tempDir.path, 'sample.png')).writeAsBytesSync(
        base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        ),
      );
      final appState = TestAppState()
        ..currentContent =
            '<img src="sample.png" alt="Capped" width="50%" height="30" />\n\n'
            '<img src="sample.png" alt="Fifth" width="20%" />\n\n'
            '<center><img src="sample.png" alt="Centred" width="10%" /></center>\n';

      await tester.pumpWidget(
        MaterialApp(
          theme: SirenTheme.light,
          home: ChangeNotifierProvider<AppState>.value(
            value: appState,
            child: Scaffold(
              body: RenderedView(filePath: p.join(tempDir.path, 'README.md')),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      Finder image(String alt) => find.byWidgetPredicate(
        (Widget w) => w is Image && w.semanticLabel == alt,
      );
      await pumpUntilImagesShow(tester, count: 3);
      final Rect fifth = tester.getRect(image('Fifth'));
      final double content = fifth.width * 5;
      expect(content, greaterThan(800));
      expect(fifth.height, fifth.width);
      final Size capped = tester.getSize(image('Capped'));
      expect(capped.width, closeTo(content / 2, 0.01));
      expect(capped.height, 30);
      final Rect centred = tester.getRect(image('Centred'));
      expect(centred.width, closeTo(content / 10, 0.01));
      expect(centred.center.dx, closeTo(fifth.left + content / 2, 0.01));
    });

    testWidgets(
      'ImageZoomDialog supports zoom in, zoom out, reset, and close',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 800));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final pngBytes = base64Decode(
          'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==',
        );

        await tester.pumpWidget(
          MaterialApp(
            theme: SirenTheme.light,
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => ImageZoomDialog.show(
                    context,
                    imageProvider: MemoryImage(pngBytes),
                    title: 'sample.png',
                  ),
                  child: const Text('Open Image'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open Image'));
        await tester.pumpAndSettle();

        expect(find.text('sample.png'), findsOneWidget);
        expect(find.text('100%'), findsOneWidget);

        await tester.tap(find.byKey(const Key('image_zoom_in_button')));
        await tester.pumpAndSettle();
        expect(find.text('125%'), findsOneWidget);

        await tester.tap(find.byKey(const Key('image_zoom_out_button')));
        await tester.pumpAndSettle();
        expect(find.text('100%'), findsOneWidget);

        await tester.tap(find.byKey(const Key('image_zoom_in_button')));
        await tester.pumpAndSettle();
        expect(find.text('125%'), findsOneWidget);

        await tester.tap(find.byKey(const Key('image_zoom_reset_pill')));
        await tester.pumpAndSettle();
        expect(find.text('100%'), findsOneWidget);

        await tester.tap(find.byKey(const Key('image_zoom_close_button')));
        await tester.pumpAndSettle();
        expect(find.byType(ImageZoomDialog), findsNothing);
      },
    );

    // An edit to the paragraph that holds an image keeps the paragraph's
    // block id, so the loader's state survives the edit and loads the new
    // source in place. Here the source changes from b.svg (loaded) to
    // a.svg and back to b.svg while a.svg is still loading.
    //
    // Reddens when the loader applies a load that a newer source replaced
    // (no check that the load is still the latest after each await): a.svg's
    // load ends after b.svg was drawn from the cache and draws a.svg, 10
    // pixels square, under the paragraph that names b.svg, 40 pixels square.
    testWidgets(
      'an image edited while its previous source loads draws the source the '
      'paragraph names',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final tempDir = Directory.systemTemp.createTempSync('siren_svg_edit_');
        addTearDown(() => tempDir.deleteSync(recursive: true));
        String square(int side) =>
            '<svg xmlns="http://www.w3.org/2000/svg" width="$side" '
            'height="$side" viewBox="0 0 $side $side"><rect width="$side" '
            'height="$side" fill="#4c1"/></svg>';
        File(p.join(tempDir.path, 'a.svg')).writeAsStringSync(square(10));
        File(p.join(tempDir.path, 'b.svg')).writeAsStringSync(square(40));
        final staleRead = _HeldRead(p.join(tempDir.path, 'a.svg'));
        IOOverrides.global = _HeldReadOverrides(staleRead);
        addTearDown(() => IOOverrides.global = null);
        final builder = SirenImageBuilder(
          basePath: tempDir.path,
          explorerRootPath: null,
          fetcher: FixtureImageFetcher({}),
        );
        final controller = MarkdownController();
        addTearDown(controller.dispose);

        Future<void> pumpSource(String file) => tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MarkdownView(
                '# Badge\n\nThe badge ![Badge]($file) reads.\n\nEnd.\n',
                controller: controller,
                options: SirenMarkdownOptions.options,
                delegates: MarkdownBuilderDelegates(
                  imagePolicy: MarkdownImagePolicy.load,
                  imageRequestBuilder: builder.build,
                ),
              ),
            ),
          ),
        );
        Finder loader() => find.byWidgetPredicate(
          (Widget w) => w.runtimeType.toString() == '_BrowserSvgImage',
        );
        await pumpSource('b.svg');
        await pumpUntilImagesShow(tester, count: 1);
        expect(
          tester.getRect(find.byType(VectorGraphic)).size,
          const Size(40, 40),
        );
        final paragraphId = controller.document.blocks[1].blockId;
        final loaderState = tester.state(loader());

        // a.svg's read is held until b.svg has been drawn again, so its end
        // is the last event of the load and the test waits on that event.
        await pumpSource('a.svg');
        expect(
          staleRead.started,
          isTrue,
          reason: 'the loader did not start reading a.svg',
        );
        await pumpSource('b.svg');
        expect(
          tester.getRect(find.byType(VectorGraphic)).size,
          const Size(40, 40),
        );

        staleRead.release.complete();
        for (var i = 0; i < 20 && !staleRead.ended; i++) {
          await tester.pump(const Duration(milliseconds: 1));
        }
        expect(
          staleRead.ended,
          isTrue,
          reason: 'the read of the superseded a.svg never ended',
        );
        // The compile that a load applied to a.svg would start runs on a
        // timer, so one more pump lets any such draw land.
        await tester.pump(const Duration(milliseconds: 1));

        expect(controller.document.blocks[1].blockId, paragraphId);
        expect(tester.state(loader()), same(loaderState));
        expect(
          tester.getRect(find.byType(VectorGraphic)).size,
          const Size(40, 40),
        );
      },
    );
  });

  group('Linked image semantics', () {
    const png =
        'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==';
    const svg =
        '<svg xmlns="http://www.w3.org/2000/svg" width="20" height="20" '
        'viewBox="0 0 20 20"><rect width="20" height="20" fill="#4c1"/></svg>';

    late Directory tempDir;

    setUp(() {
      tempDir = Directory.systemTemp.createTempSync('siren_linked_img_');
      File(p.join(tempDir.path, 'raster.png'))
          .writeAsBytesSync(base64Decode(png));
      File(p.join(tempDir.path, 'vector.svg')).writeAsStringSync(svg);
    });
    tearDown(() => tempDir.deleteSync(recursive: true));

    // One image per way SirenImageBuilder draws one: a local raster file, a
    // base64 data image, a local SVG, a network image, and an image whose file is missing (the broken-image
    // fallback). Each is sized so it is laid out before it decodes. An image
    // takes its way's name as its alt unless [alt] is given, and under
    // [titled] takes "<way> title" as its title.
    String images({required bool linked, String? alt, bool titled = false}) {
      String img(String src, String way) {
        final title = titled ? ' title="$way title"' : '';
        final tag =
            '<img src="$src" alt="${alt ?? way}"$title width="20" height="20">';
        return linked ? '<a href="https://example.com/$way">$tag</a>' : tag;
      }

      return [
        img('raster.png', 'Raster'),
        img('data:image/png;base64,$png', 'Data'),
        img('vector.svg', 'Vector'),
        img('https://example.com/net.png', 'Network'),
        img('missing.png', 'Missing'),
      ].map((line) => '$line\n').join('\n');
    }

    Future<void> pumpRendered(WidgetTester tester, String source) async {
      await tester.binding.setSurfaceSize(const Size(1000, 900));
      addTearDown(() => tester.binding.setSurfaceSize(null));
      final appState = TestAppState()
        ..currentContent = source
        ..imageFetcher = FixtureImageFetcher({
          'https://example.com/net.png': SirenImagePayload.of(
            base64Decode(png),
          ),
        });
      await tester.pumpWidget(
        MaterialApp(
          theme: SirenTheme.light,
          home: ChangeNotifierProvider<AppState>.value(
            value: appState,
            child: Scaffold(
              body: RenderedView(filePath: p.join(tempDir.path, 'README.md')),
            ),
          ),
        ),
      );
      await pumpUntilImagesShow(tester, count: 4);
    }

    // The nodes a screen reader meets, in its order.
    List<SemanticsNode> spoken(WidgetTester tester) =>
        tester.semantics.simulatedAccessibilityTraversal().toList();

    // The one spoken node whose label contains [text].
    SemanticsNode spokenWith(WidgetTester tester, String text) {
      final nodes = [
        for (final node in spoken(tester))
          if (node.getSemanticsData().label.contains(text)) node,
      ];
      expect(nodes, hasLength(1), reason: 'spoken nodes holding "$text"');
      return nodes.single;
    }

    // Reddens when a way of drawing an image keeps its image flag inside a
    // link (the image's own semantics, an Image or VectorGraphic without
    // excludeFromSemantics): the
    // link's one node carries both flags, which macOS and Windows announce
    // as an image, dropping the link. Reddens too when the linked image
    // loses its alt as a label (the link is unnamed), or when the broken-image
    // fallback reads its drawn alt after its label (the alt is read twice).
    testWidgets('a linked image is one link node named by its alt', (
      WidgetTester tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpRendered(tester, images(linked: true));

      for (final alt in ['Raster', 'Data', 'Vector', 'Network']) {
        final node = spokenWith(tester, alt);
        expect(node.getSemanticsData().label, alt, reason: alt);
        expect(node, isSemantics(isLink: true, isImage: false), reason: alt);
      }
      final missing = spokenWith(tester, 'Missing');
      expect(missing.getSemanticsData().label, 'Image failed to load: Missing');
      expect(missing, isSemantics(isLink: true, isImage: false));
      handle.dispose();
    });

    // Reddens when an image outside a link loses its image flag or its alt
    // as a label (the linked rule reaches images it does not cover).
    testWidgets('an unlinked image is an image node named by its alt', (
      WidgetTester tester,
    ) async {
      final handle = tester.ensureSemantics();
      await pumpRendered(tester, images(linked: false));

      for (final alt in ['Raster', 'Data', 'Vector', 'Network']) {
        final node = spokenWith(tester, alt);
        expect(node.getSemanticsData().label, alt, reason: alt);
        expect(node, isSemantics(isImage: true, isLink: false), reason: alt);
      }
      expect(
        spokenWith(tester, 'Missing').getSemanticsData().label,
        'Image failed to load: Missing',
      );
      handle.dispose();
    });

    // Reddens when an image's name stops falling back to its title when its
    // alt is empty (`_ImageSemantics.nameOf` returning `null` in place of the
    // title: a linked image leaves its link unnamed), or when the name tests
    // the alt untrimmed (an alt of one space names the link with a blank).
    for (final alt in ['', ' ']) {
      testWidgets('a linked image with alt "$alt" is one link node named by '
          'its title', (WidgetTester tester) async {
        final handle = tester.ensureSemantics();
        await pumpRendered(
          tester,
          images(linked: true, alt: alt, titled: true),
        );

        for (final way in ['Raster', 'Data', 'Vector', 'Network']) {
          final node = spokenWith(tester, '$way title');
          expect(node.getSemanticsData().label, '$way title', reason: way);
          expect(node, isSemantics(isLink: true, isImage: false), reason: way);
        }
        final missing = spokenWith(tester, 'Missing title');
        expect(
          missing.getSemanticsData().label,
          'Image failed to load: Missing title',
        );
        expect(missing, isSemantics(isLink: true, isImage: false));
        handle.dispose();
      });
    }

    // Reddens when an image outside a link with an empty alt is not named by
    // its title (a local or data image falls back to no name), so the rule
    // names linked and unlinked images differently.
    testWidgets('an unlinked image with an empty alt is an image node named '
        'by its title', (WidgetTester tester) async {
      final handle = tester.ensureSemantics();
      await pumpRendered(tester, images(linked: false, alt: '', titled: true));

      for (final way in ['Raster', 'Data', 'Vector', 'Network']) {
        final node = spokenWith(tester, '$way title');
        expect(node.getSemanticsData().label, '$way title', reason: way);
        expect(node, isSemantics(isImage: true, isLink: false), reason: way);
      }
      handle.dispose();
    });

    // Reddens when a linked image with neither alt nor title names its part
    // of the link (`_ImageSemantics.of` handing the link a fallback such as
    // the file name an unlinked network image reads as).
    testWidgets('a linked image with neither alt nor title adds no name to '
        'its link', (WidgetTester tester) async {
      final handle = tester.ensureSemantics();
      await pumpRendered(
        tester,
        [
          for (final (src, way) in [
            ('raster.png', 'Raster'),
            ('data:image/png;base64,$png', 'Data'),
            ('vector.svg', 'Vector'),
            ('https://example.com/net.png', 'Network'),
          ])
            '<a href="https://example.com/$way"><img src="$src" alt="" '
                'width="20" height="20"> Go $way</a>\n',
        ].join('\n'),
      );

      // Each link is one node, named by its text alone.
      expect(
        [
          for (final node in spoken(tester))
            if (node.getSemanticsData().flagsCollection.isLink)
              node.getSemanticsData().label.trim(),
        ],
        [
          for (final way in ['Raster', 'Data', 'Vector', 'Network']) 'Go $way',
        ],
      );
      handle.dispose();
    });

    // The loader compiles the SVG to a vector graphic.
    //
    // Reddens when the loader's vector graphic keeps its own semantics inside
    // a link (the link's node carries the image flag) or drops its alt there
    // (the link is unnamed), or when outside a link it loses its image flag.
    for (final linked in [true, false]) {
      testWidgets('a loader-drawn SVG ${linked ? 'inside' : 'outside'} a link '
          'is ${linked ? 'one link node' : 'an image node'} named by its alt', (
        WidgetTester tester,
      ) async {
        await tester.binding.setSurfaceSize(const Size(800, 600));
        addTearDown(() => tester.binding.setSurfaceSize(null));
        final handle = tester.ensureSemantics();
        final builder = SirenImageBuilder(
          basePath: tempDir.path,
          explorerRootPath: null,
          fetcher: FixtureImageFetcher({}),
        );
        const tag = '<img src="vector.svg" alt="Loaded" width="20">';
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: MarkdownView(
                linked ? '<a href="https://example.com/">$tag</a>\n' : '$tag\n',
                options: SirenMarkdownOptions.options,
                delegates: MarkdownBuilderDelegates(
                  imagePolicy: MarkdownImagePolicy.load,
                  onTapLink: (destination, title) {},
                  imageRequestBuilder: builder.build,
                ),
              ),
            ),
          ),
        );
        await pumpUntilImagesShow(tester, count: 1);
        expect(find.byType(VectorGraphic), findsOneWidget);

        final node = spokenWith(tester, 'Loaded');
        expect(node.getSemanticsData().label, 'Loaded');
        expect(node, isSemantics(isLink: linked, isImage: !linked));
        handle.dispose();
      });
    }
  });

  group('OutlineView & RenderedView Navigation Integration', () {
    testWidgets(
      'OutlineView extracts MarkdownEngine outline and navigates RenderedView to deduplicated heading slugs',
      (WidgetTester tester) async {
        await tester.binding.setSurfaceSize(const Size(1280, 500));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        final filler = List<String>.generate(
          25,
          (i) => 'Filler paragraph $i between sections.',
        ).join('\n\n');

        final markdownData =
            '''---
title: Guide
# Comment inside frontmatter
---

# Overview

```bash
# Comment inside fenced code
```

$filler

## Overview

Second overview section.
''';

        final appState = TestAppState()..currentContent = markdownData;

        await tester.pumpWidget(
          MaterialApp(
            theme: SirenTheme.light,
            home: ChangeNotifierProvider<AppState>.value(
              value: appState,
              child: const Scaffold(
                body: Row(
                  children: [
                    SizedBox(width: 240, child: OutlineView()),
                    Expanded(child: RenderedView(filePath: 'guide.md')),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(
          find.descendant(
            of: find.byType(OutlineView),
            matching: find.text('Comment inside frontmatter'),
          ),
          findsNothing,
        );
        expect(
          find.descendant(
            of: find.byType(OutlineView),
            matching: find.text('Comment inside fenced code'),
          ),
          findsNothing,
        );
        final outlineItemsFinder = find.descendant(
          of: find.byType(OutlineView),
          matching: find.text('Overview'),
        );
        expect(outlineItemsFinder, findsNWidgets(2));

        final scrollable = tester.state<ScrollableState>(
          find.descendant(
            of: find.byType(RenderedView),
            matching: find.byType(Scrollable),
          ),
        );
        expect(scrollable.position.pixels, equals(0.0));

        // Tap the second 'Overview' item in OutlineView (deduplicated slug 'overview-1')
        await tester.tap(outlineItemsFinder.last);
        await tester.pumpAndSettle();

        expect(appState.recordedScrollCalls, isNotEmpty);
        expect(appState.recordedScrollCalls.last.text, equals('overview-1'));
        expect(appState.recordedScrollCalls.last.lineNumber, greaterThan(0));
        expect(scrollable.position.pixels, greaterThan(0.0));
      },
    );

    // A README hero: HTML headings that hold only an image without an alt, one
    // of them linked, and one that holds an image and a name broken over two
    // lines by `<br>`, which lists as the image's alt and the name.
    //
    // Reddens when a row draws its heading's outline text as it comes (an
    // image-only heading is a blank row, and the `<br>` heading's row holds a
    // line break), or when OutlineView drops a textless heading's row (GitHub's
    // Outline lists it) or stops jumping to it.
    testWidgets(
      'OutlineView lists a textless heading as an untitled row and draws each heading on one line',
      (WidgetTester tester) async {
        final appState = TestAppState()
          ..currentContent =
              '<h1 align="center"><img src="logo.png" width="200"></h1>\n'
              '\n'
              '<h2 align="center">\n'
              '  <a href="https://x"><img src="b.svg"></a>\n'
              '</h2>\n'
              '\n'
              '<h1 align="center"><img alt="Siren"><br>Siren<br>Viewer</h1>\n'
              '\n'
              '# Real\n';

        await tester.pumpWidget(
          MaterialApp(
            theme: SirenTheme.light,
            home: ChangeNotifierProvider<AppState>.value(
              value: appState,
              child: const Scaffold(
                body: SizedBox(width: 240, child: OutlineView()),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final rows = tester
            .widgetList<Text>(
              find.descendant(
                of: find.byType(OutlineView),
                matching: find.byType(Text),
              ),
            )
            .map((text) => text.data)
            .toList();
        expect(rows, <String>[
          untitledHeadingLabel,
          untitledHeadingLabel,
          'Siren Siren Viewer',
          'Real',
        ]);

        // The first textless heading has no slug, so its row jumps by line;
        // the second holds two spaces around its image, which GitHub turns into
        // a slug of two hyphens.
        await tester.tap(find.text(untitledHeadingLabel).first);
        await tester.pump();
        expect(appState.recordedScrollCalls.last, (lineNumber: 1, text: ''));
        await tester.tap(find.text(untitledHeadingLabel).last);
        await tester.pump();
        expect(appState.recordedScrollCalls.last, (lineNumber: 3, text: '--'));
      },
    );

    // Reddens when OutlineView drops the `document.source != content` guard
    // (the first file's heading stays listed while the long second file
    // parses) or stops passing the new text to its reader (the second file's
    // headings never appear).
    testWidgets(
      'OutlineView follows the active text, shows no stale headings while a long file parses in the background, then lists its headings',
      (WidgetTester tester) async {
        final appState = TestAppState()..currentContent = '# Short File\n';

        await tester.pumpWidget(
          MaterialApp(
            theme: SirenTheme.light,
            home: ChangeNotifierProvider<AppState>.value(
              value: appState,
              child: const Scaffold(
                body: SizedBox(width: 240, child: OutlineView()),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('Short File'), findsOneWidget);

        // Longer than MarkdownDocumentReader.defaultSyncThreshold, so the
        // reader parses it on a background isolate.
        final filler = List<String>.filled(
          120,
          'Filler sentence that pads the document past the sync threshold.',
        ).join('\n\n');
        appState.setContent('# Long File\n\n$filler\n\n## Long File\n');
        await tester.pump();
        expect(appState.currentContent.length, greaterThan(4096));
        expect(find.text('Short File'), findsNothing);
        expect(find.text('Long File'), findsNothing);

        for (
          var i = 0;
          i < 100 && find.text('Long File').evaluate().isEmpty;
          i++
        ) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 20)),
          );
          await tester.pump();
        }
        expect(find.text('Long File'), findsNWidgets(2));

        await tester.tap(find.text('Long File').last);
        await tester.pump();
        expect(appState.recordedScrollCalls.last.text, equals('long-file-1'));
      },
    );
  });
}

/// A read of one file that the test holds until it releases it, and that
/// records when it started and when it ended.
class _HeldRead {
  _HeldRead(this.path);

  final String path;
  final Completer<void> release = Completer<void>();
  bool started = false;
  bool ended = false;
}

/// Hands out a [File] for [_HeldRead.path] whose `readAsString` waits on the
/// held read; every other path gets the real file.
base class _HeldReadOverrides extends IOOverrides {
  _HeldReadOverrides(this._read);

  final _HeldRead _read;

  @override
  File createFile(String path) {
    IOOverrides.global = null;
    final File real;
    try {
      real = File(path);
    } finally {
      IOOverrides.global = this;
    }
    return path == _read.path ? _HeldFile(real, _read) : real;
  }
}

class _HeldFile implements File {
  _HeldFile(this._real, this._read);

  final File _real;
  final _HeldRead _read;

  @override
  String get path => _real.path;

  @override
  bool existsSync() => _real.existsSync();

  @override
  FileStat statSync() => _real.statSync();

  @override
  RandomAccessFile openSync({FileMode mode = FileMode.read}) =>
      _real.openSync(mode: mode);

  @override
  Future<String> readAsString({Encoding encoding = utf8}) async {
    _read.started = true;
    await _read.release.future;
    final text = _real.readAsStringSync(encoding: encoding);
    _read.ended = true;
    return text;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) =>
      throw UnimplementedError('${invocation.memberName} on a held file');
}
