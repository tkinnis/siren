import 'dart:async';
import 'dart:io';
import 'dart:ui' show BoxHeightStyle;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_engine_flutter/markdown_engine_flutter.dart';
// The render object of a paragraph of plain text, which has no public name.
// ignore: implementation_imports
import 'package:markdown_engine_flutter/src/fast_text.dart'
    show RenderMarkdownParagraph;
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:siren/app_state.dart';
import 'package:siren/raw_view.dart';
import 'package:siren/rendered_view.dart';
import 'package:siren/siren_image_fetcher.dart';
import 'package:siren/theme.dart';
import 'package:vector_graphics/vector_graphics_compat.dart';

/// An [AppState] with [source] open as a file in a temporary directory that
/// the test removes when it ends.
Future<AppState> openSource(
  WidgetTester tester,
  String source, {
  bool rendered = true,
}) async {
  late Directory tempDir;
  late AppState appState;
  await tester.runAsync(() async {
    SharedPreferences.setMockInitialValues({});
    tempDir = Directory.systemTemp.createTempSync('siren_test_');
    final filePath = p.canonicalize(p.join(tempDir.path, 'test.md'));
    File(filePath).writeAsStringSync(source);
    appState = await AppState.create();
    await appState.openFile(filePath);
    await MarkdownBuiltInRenderers.warmUp();
  });
  addTearDown(() => tempDir.deleteSync(recursive: true));
  appState.setRenderedView(rendered);
  return appState;
}

/// Pumps the active file of [appState] in the view its mode names, with
/// [leading] beside it, in a window of [size].
///
/// [mediaQuery] changes the media query the app inherits.
Future<void> pumpSirenView(
  WidgetTester tester,
  AppState appState, {
  Size size = const Size(1000, 600),
  ThemeData? theme,
  Widget? leading,
  MediaQueryData Function(MediaQueryData)? mediaQuery,
}) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  final filePath = appState.currentFilePath!;
  final view = appState.isRenderedView
      ? RenderedView(filePath: filePath)
      : MarkdownRawView(filePath: filePath);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? SirenTheme.light,
      builder: mediaQuery == null
          ? null
          : (context, child) => MediaQuery(
              data: mediaQuery(MediaQuery.of(context)),
              child: child!,
            ),
      home: ChangeNotifierProvider<AppState>.value(
        value: appState,
        child: Scaffold(
          body: leading == null
              ? view
              : Row(
                  children: [
                    SizedBox(width: 240, child: leading),
                    Expanded(child: view),
                  ],
                ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The code and rich paragraphs drawn below [root], in tree order.
List<RenderParagraph> paragraphsIn(Finder root) => <RenderParagraph>[
  for (final drawn in drawnText(root))
    if (drawn.box case final RenderParagraph paragraph) paragraph,
];

/// The one paragraph below [root] whose text holds [text].
RenderParagraph paragraphWith(Finder root, String text) =>
    paragraphsIn(root)
        .where((para) => para.text.toPlainText().contains(text))
        .single;

/// The text below [root] as it is painted, one entry for each run of text laid
/// out on its own, in tree order.
List<({RenderBox box, InlineSpan text})> drawnText(Finder root) {
  final out = <({RenderBox box, InlineSpan text})>[];
  void visit(RenderObject object) {
    if (object is RenderParagraph) out.add((box: object, text: object.text));
    if (object is RenderMarkdownParagraph) {
      out.add((box: object, text: object.paintedText));
    }
    object.visitChildren(visit);
  }

  for (final element in root.evaluate()) {
    visit(element.renderObject!);
  }
  return out;
}

/// The style [text] draws in: the style of the first leaf span below [root]
/// that holds it, merged over its ancestors' styles.
TextStyle drawnStyle(Finder root, String text) {
  TextStyle? found;
  void visit(InlineSpan span, TextStyle inherited) {
    if (span is! TextSpan || found != null) return;
    final style = inherited.merge(span.style);
    if (span.text?.contains(text) ?? false) {
      found = style;
      return;
    }
    for (final child in span.children ?? const <InlineSpan>[]) {
      visit(child, style);
    }
  }

  for (final drawn in drawnText(root)) {
    visit(drawn.text, const TextStyle());
    if (found != null) return found!;
  }
  throw TestFailure('No text below $root holds "$text".');
}

/// The body of every code block Siren draws.
final Finder codeBody = find.byWidgetPredicate(
  (w) =>
      w.key is ValueKey<String> &&
      (w.key! as ValueKey<String>).value.startsWith('code-block-text-'),
);

/// The box on screen of the first [text] in [paragraph], as tall as its line.
Rect lineRectOf(RenderParagraph paragraph, String text) {
  final start = paragraph.text.toPlainText().indexOf(text);
  final box = paragraph
      .getBoxesForSelection(
        TextSelection(baseOffset: start, extentOffset: start + text.length),
        boxHeightStyle: BoxHeightStyle.max,
      )
      .first
      .toRect();
  return MatrixUtils.transformRect(paragraph.getTransformTo(null), box);
}

/// The contrast ratio of [foreground] with [fill] composited over [surface].
double contrastOn(Color foreground, Color fill, [Color? surface]) {
  final base = surface == null ? fill : Color.alphaBlend(fill, surface);
  final a = Color.alphaBlend(foreground, base).computeLuminance() + 0.05;
  final b = base.computeLuminance() + 0.05;
  return a > b ? a / b : b / a;
}

/// Records what the app copies, in place of the system clipboard, until the
/// test ends.
List<String> captureCopies(WidgetTester tester) {
  final copied = <String>[];
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') {
      copied.add((call.arguments as Map<dynamic, dynamic>)['text'] as String);
    }
    return null;
  });
  addTearDown(
    () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
  );
  return copied;
}

/// Presses [keys] with the Command key held.
Future<void> pressWithCommand(
  WidgetTester tester,
  List<LogicalKeyboardKey> keys,
) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.meta);
  for (final key in keys) {
    await tester.sendKeyEvent(key);
  }
  await tester.sendKeyUpEvent(LogicalKeyboardKey.meta);
  await tester.pumpAndSettle();
}

/// The column the character at [offset] of [paragraph] starts at, in
/// advances of [unit] pixels from the start of the text.
double columnOf(RenderParagraph paragraph, int offset, double unit) =>
    paragraph.getOffsetForCaret(TextPosition(offset: offset), Rect.zero).dx /
    unit;

/// The advance of one character of [paragraph], with its letter spacing,
/// measured on the second character: the first is drawn half its letter
/// spacing in.
double advanceOf(RenderParagraph paragraph) =>
    columnOf(paragraph, 2, 1) - columnOf(paragraph, 1, 1);

/// Pumps until at least [count] images are in the tree and every one is
/// drawn: a raster image once it is decoded, a vector one once its picture is.
Future<void> pumpUntilImagesShow(WidgetTester tester, {int count = 0}) async {
  bool shown() {
    // An image that has not loaded can be a block of no height, which counts
    // as offstage.
    final rasters = tester.widgetList<RawImage>(
      find.byType(RawImage, skipOffstage: false),
    );
    final vector = find.byType(VectorGraphic, skipOffstage: false);
    final vectors = vector.evaluate();
    return rasters.length + vectors.length >= count &&
        rasters.every((raw) => raw.image != null) &&
        find
                .descendant(
                  of: vector,
                  matching: find.byType(FittedBox, skipOffstage: false),
                  skipOffstage: false,
                )
                .evaluate()
                .length ==
            vectors.length;
  }

  for (var i = 0; i < 200 && !shown(); i++) {
    // Files are read and images decoded on real I/O, off the fake clock; an
    // SVG compiles on a timer, which each pump's millisecond runs.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
    await tester.pump(const Duration(milliseconds: 1));
  }
  expect(shown(), isTrue, reason: 'an image was not drawn within a second');
  await tester.pumpAndSettle();
}

/// Answers each address with the image a test gives it, and any other address
/// as missing.
class FixtureImageFetcher implements SirenImageFetcher {
  FixtureImageFetcher(this.images);

  final Map<String, FutureOr<SirenImagePayload?>> images;

  @override
  FutureOr<SirenImagePayload?> fetch(Uri url) => images['$url'];

  @override
  void clear() {}
}
