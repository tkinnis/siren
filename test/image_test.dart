import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_engine_flutter/markdown_engine_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:siren/app_state.dart';
import 'package:siren/image_zoom_dialog.dart';
import 'package:siren/siren_image_builder.dart';
import 'package:siren/siren_image_fetcher.dart';
import 'package:siren/siren_markdown_options.dart';
import 'package:siren/theme.dart';
import 'package:vector_graphics/vector_graphics_compat.dart';

import 'support/siren_harness.dart';

/// A PNG of [width] by [height] pixels.
Future<Uint8List> _png(WidgetTester tester, int width, int height) async {
  final bytes = await tester.runAsync(() async {
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawColor(const Color(0xFF00A080), BlendMode.src);
    final image = await recorder.endRecording().toImage(width, height);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data!.buffer.asUint8List();
  });
  return bytes!;
}

String _svg(int width, int height) =>
    '<svg xmlns="http://www.w3.org/2000/svg" width="$width" height="$height" '
    'viewBox="0 0 $width $height"><rect width="$width" height="$height" '
    'fill="#4c1"/></svg>';

/// A Markdown view 800 wide over [source] whose images [draw] draws.
Future<void> _pump(
  WidgetTester tester,
  String source, {
  required MarkdownImageRequestBuilder draw,
}) async {
  await tester.binding.setSurfaceSize(const Size(1000, 1200));
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(
    MaterialApp(
      theme: SirenTheme.light,
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 800,
            child: MarkdownTheme(
              data: SirenTheme.markdownTheme(Brightness.light, 14),
              child: MarkdownView(
                // A view of its own for each source, with no state carried
                // over.
                key: UniqueKey(),
                source,
                options: SirenMarkdownOptions.options,
                padding: EdgeInsets.zero,
                delegates: MarkdownBuilderDelegates(
                  imagePolicy: MarkdownImagePolicy.load,
                  onTapLink: (destination, title) {},
                  imageRequestBuilder: draw,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The boxes the engine sizes images in, in tree order.
final Finder _imageBox = find.byWidgetPredicate(
  (w) => w.runtimeType.toString() == 'MarkdownPercentSizedImage',
);

/// The rectangle a drawn image fills, from the top left of its box.
Rect _drawnRect(WidgetTester tester, Finder box) {
  final origin = tester.getTopLeft(box);
  final vector = find.descendant(of: box, matching: find.byType(VectorGraphic));
  if (vector.evaluate().isNotEmpty) {
    return tester.getRect(vector).shift(-origin);
  }
  final raster = find.descendant(of: box, matching: find.byType(RawImage));
  final render = tester.renderObject<RenderImage>(raster);
  final canvas = TestRecordingCanvas();
  render.paint(TestRecordingPaintingContext(canvas), Offset.zero);
  final drawn = canvas.invocations
      .map((recorded) => recorded.invocation)
      .firstWhere((call) => call.memberName == #drawImageRect);
  return (drawn.positionalArguments[2] as Rect).shift(
    tester.getTopLeft(raster) - origin,
  );
}

/// Matches an image box that paints the light theme's image fill.
final PaintPattern _paintsImageFill = paints
  ..rrect(
    color: SirenTheme.markdownTheme(
      Brightness.light,
      14,
    ).effectiveImageBackground,
  );

Matcher _rectNear(Rect rect) => within<Rect>(
  distance: 0.01,
  from: rect,
  distanceFunction: (a, b) => [
    (a.left - b.left).abs(),
    (a.top - b.top).abs(),
    (a.right - b.right).abs(),
    (a.bottom - b.bottom).abs(),
  ].reduce((x, y) => x > y ? x : y),
);

void main() {
  late Directory tempDir;
  setUp(() => tempDir = Directory.systemTemp.createTempSync('siren_image_'));
  tearDown(() => tempDir.deleteSync(recursive: true));

  SirenImageBuilder builderFor(SirenImageFetcher fetcher) => SirenImageBuilder(
    basePath: tempDir.path,
    explorerRootPath: null,
    fetcher: fetcher,
  );

  group('An image takes the box and the picture GitHub gives it', () {
    // Reddens when a raster image drops its fit: the one pixel stays one
    // pixel in the middle of its box.
    testWidgets('a one-pixel image fills the width it is given', (
      tester,
    ) async {
      File(p.join(tempDir.path, 'dot.png'))
          .writeAsBytesSync(await _png(tester, 1, 1));
      for (final (width, side) in [('50%', 400.0), ('600', 600.0)]) {
        await _pump(
          tester,
          '<img src="dot.png" width="$width">\n',
          draw: builderFor(FixtureImageFetcher({})).build,
        );
        await pumpUntilImagesShow(tester, count: 1);
        expect(tester.getSize(_imageBox), Size.square(side), reason: width);
        expect(
          _drawnRect(tester, _imageBox),
          _rectNear(Offset.zero & Size.square(side)),
          reason: width,
        );
      }
    });

    // Each way Siren draws an image is compared with the engine's drawing of
    // a decoded image of the same size, 40 by 10.
    //
    // Reddens when a path hard-codes a fit (contain letterboxes the
    // picture where the engine's does not, and the reverse), adds padding,
    // or gives the picture a pixel size of its own.
    for (final linked in [false, true]) {
      testWidgets('every kind of image draws as the engine draws it'
          '${linked ? ', inside a link' : ''}', (tester) async {
        final bytes = await _png(tester, 40, 10);
        File(p.join(tempDir.path, 'a.png')).writeAsBytesSync(bytes);
        File(p.join(tempDir.path, 'a.svg')).writeAsStringSync(_svg(40, 10));
        const host = 'https://github.com/o/r/raw/main';
        final builder = builderFor(
          FixtureImageFetcher({
            '$host/a.png': SirenImagePayload.of(bytes),
            '$host/a.svg': SirenImagePayload.svg(_svg(40, 10)),
          }),
        );
        String img(String src, String size) {
          final tag = '<img src="$src" alt="Picture" $size>';
          return '${linked ? '<a href="https://example.com/">$tag</a>' : tag}\n';
        }

        for (final size in [
          '',
          'width="50%"',
          'width="50%" height="30"',
          'width="80"',
          'width="80" height="80"',
          'width="80" height="10"',
          'height="5"',
        ]) {
          await _pump(
            tester,
            img('a.png', size),
            draw: (context, request) => sizeMarkdownImage(
              request.node,
              Image.memory(bytes, fit: markdownImageFit(request.node)),
              theme: MarkdownTheme.of(context),
            ),
          );
          await pumpUntilImagesShow(tester, count: 1);
          final box = tester.getSize(_imageBox);
          final drawn = _drawnRect(tester, _imageBox);
          expect(box.isEmpty, isFalse, reason: size);

          for (final src in ['a.png', 'a.svg', '$host/a.png', '$host/a.svg']) {
            final reason = '$size $src';
            await _pump(tester, img(src, size), draw: builder.build);
            await pumpUntilImagesShow(tester, count: 1);
            expect(tester.getSize(_imageBox), box, reason: reason);
            expect(
              _drawnRect(tester, _imageBox),
              _rectNear(drawn),
              reason: reason,
            );
          }
        }
      });
    }

    // Reddens when the box is not given the theme: the picture sits on the
    // page with nothing under it.
    testWidgets('a remote image with both sizes set sits on the image fill', (
      tester,
    ) async {
      const url = 'https://example.com/a.svg';
      await _pump(
        tester,
        '<img src="$url" width="80" height="80">\n',
        draw: builderFor(
          FixtureImageFetcher({url: SirenImagePayload.svg(_svg(40, 10))}),
        ).build,
      );
      await pumpUntilImagesShow(tester, count: 1);
      expect(tester.getSize(_imageBox), const Size(80, 80));
      expect(
        _drawnRect(tester, _imageBox),
        _rectNear(const Rect.fromLTWH(0, 30, 80, 20)),
      );
      expect(tester.renderObject(_imageBox), _paintsImageFill);
    });

    // Reddens when a loading image takes a size of its own (80 by 20, say)
    // in place of the box its attributes give it.
    testWidgets('a loading image holds the box its attributes give it', (
      tester,
    ) async {
      const url = 'https://github.com/o/r/raw/main/slow.png';
      final answer = Completer<SirenImagePayload?>();
      final builder = builderFor(FixtureImageFetcher({url: answer.future}));
      await _pump(
        tester,
        '<img src="$url" width="80" height="40">\n\n'
        '<img src="$url" width="80">\n\n'
        '<img src="$url">\n',
        draw: builder.build,
      );
      expect(
        [for (var i = 0; i < 3; i++) tester.getSize(_imageBox.at(i))],
        [const Size(80, 40), const Size(80, 0), Size.zero],
      );
      answer.complete(null);
      await tester.pumpAndSettle();
    });

    // Reddens when a vector image reports its natural width to the table in
    // place of the width it is given.
    testWidgets('an SVG in a table cell takes the width it is given', (
      tester,
    ) async {
      File(p.join(tempDir.path, 'a.svg')).writeAsStringSync(_svg(400, 100));
      await _pump(
        tester,
        '<table><tr><td><img src="a.svg" width="80" height="20"></td>'
        '<td><img src="a.svg" width="4"></td></tr></table>\n',
        draw: builderFor(FixtureImageFetcher({})).build,
      );
      await pumpUntilImagesShow(tester, count: 2);
      expect(
        tester
            .renderObject<RenderBox>(_imageBox.first)
            .getMaxIntrinsicWidth(double.infinity),
        80,
      );
      expect(tester.getSize(_imageBox.first), const Size(80, 20));
      expect(tester.getSize(_imageBox.last), const Size(4, 1));
    });
  });

  group('A network image', () {
    const url = 'https://github.com/o/r/raw/main/net.png';

    // Reddens when a network raster image is drawn without the lightbox.
    testWidgets('opens in the lightbox when it is outside a link', (
      tester,
    ) async {
      final bytes = await _png(tester, 40, 10);
      await _pump(
        tester,
        '![Net]($url)\n',
        draw: builderFor(
          FixtureImageFetcher({url: SirenImagePayload.of(bytes)}),
        ).build,
      );
      await pumpUntilImagesShow(tester, count: 1);
      await tester.tap(find.byType(RawImage));
      await tester.pumpAndSettle();
      expect(find.byType(ImageZoomDialog), findsOneWidget);
      expect(
        tester.widget<ImageZoomDialog>(find.byType(ImageZoomDialog)).title,
        'Net',
      );
    });

    // Reddens when an image that failed keeps the box of its attributes
    // around its alt, or draws nothing.
    testWidgets('that is missing draws a broken-image icon and its alt', (
      tester,
    ) async {
      await _pump(
        tester,
        '<img src="$url" alt="Missing picture" width="600">\n',
        draw: builderFor(FixtureImageFetcher({})).build,
      );
      expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
      expect(find.textContaining('Missing picture'), findsOneWidget);
      expect(_imageBox, findsNothing);
      expect(tester.takeException(), isNull);
    });

    // Reddens when an SVG that does not compile is drawn as an empty box.
    testWidgets('that is an SVG with an error in it draws as a missing one', (
      tester,
    ) async {
      await _pump(
        tester,
        '![Bad]($url)\n',
        draw: builderFor(
          FixtureImageFetcher({
            url: SirenImagePayload.svg(
              '<svg width="9" height="9"><path d="Mx"/></svg>',
            ),
          }),
        ).build,
      );
      expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    });

    // Reddens when a row scrolled back into view asks for its image again
    // and draws a frame without it.
    testWidgets('that is fetched already draws in the first frame', (
      tester,
    ) async {
      final builder = builderFor(
        FixtureImageFetcher({url: SirenImagePayload.svg(_svg(40, 10))}),
      );
      await _pump(tester, '![Net]($url)\n', draw: builder.build);
      await pumpUntilImagesShow(tester, count: 1);
      final state = find.byKey(const ValueKey<String>('network_image_$url'));
      await tester.pumpWidget(const SizedBox());
      expect(state, findsNothing);
      await tester.pumpWidget(
        MaterialApp(
          home: MarkdownView(
            '![Net]($url)\n',
            options: SirenMarkdownOptions.options,
            delegates: MarkdownBuilderDelegates(
              imagePolicy: MarkdownImagePolicy.load,
              imageRequestBuilder: builder.build,
            ),
          ),
        ),
      );
      expect(find.byType(VectorGraphic), findsOneWidget);
    });

    // Reddens when the loading or the broken state of a linked image drops
    // the link's name, or when an image outside a link loses its own.
    for (final linked in [true, false]) {
      testWidgets('${linked ? 'inside' : 'outside'} a link keeps its name '
          'while it loads, once loaded and when it failed', (tester) async {
        final handle = tester.ensureSemantics();
        final bytes = await _png(tester, 40, 10);
        const tag = '<img src="$url" alt="Net" width="40" height="10">';
        final source = linked
            ? '<a href="https://example.com/">$tag</a>\n'
            : '$tag\n';
        List<(String, bool, bool)> spoken() => [
          for (final node in tester.semantics.simulatedAccessibilityTraversal())
            if (node.getSemanticsData() case final SemanticsData data)
              (
                data.label,
                data.flagsCollection.isLink,
                data.flagsCollection.isImage,
              ),
        ];

        final answer = Completer<SirenImagePayload?>();
        await _pump(
          tester,
          source,
          draw: builderFor(FixtureImageFetcher({url: answer.future})).build,
        );
        expect(spoken(), linked ? [('Net', true, false)] : isEmpty);

        answer.complete(SirenImagePayload.of(bytes));
        await tester.pump();
        await pumpUntilImagesShow(tester, count: 1);
        expect(spoken(), [('Net', linked, !linked)]);

        await _pump(
          tester,
          source,
          draw: builderFor(FixtureImageFetcher({})).build,
        );
        expect(spoken(), [('Image failed to load: Net', linked, false)]);
        handle.dispose();
      });
    }
  });

  group('The HTTP fetcher', () {
    final url = Uri.parse('https://example.com/a.svg');

    // Reddens when an answer is not kept (a second request), when two loads
    // of one address each make a request, or when clear() keeps the answer.
    test('asks once for an address until it is cleared', () async {
      final client = _FakeHttpClient()..body = utf8.encode(_svg(40, 10));
      final fetcher = HttpSirenImageFetcher(createClient: () => client);
      final both = await Future.wait([
        Future.value(fetcher.fetch(url)),
        Future.value(fetcher.fetch(url)),
      ]);
      expect(client.requests, 1);
      expect(both.first!.svg!.naturalSize, const Size(40, 10));
      expect(both.last, same(both.first));
      expect(fetcher.fetch(url), same(both.first));

      fetcher.clear();
      expect(await fetcher.fetch(url), isNot(same(both.first)));
      expect(client.requests, 2);
    });

    // Reddens when a failed answer is kept.
    test('asks again for an address that failed', () async {
      final client = _FakeHttpClient()..status = 404;
      final fetcher = HttpSirenImageFetcher(createClient: () => client);
      expect(await fetcher.fetch(url), isNull);
      client
        ..status = 200
        ..body = utf8.encode(_svg(40, 10));
      expect(await fetcher.fetch(url), isNotNull);
      expect(client.requests, 2);
    });

    // Reddens when an answer that was on its way when the fetcher was
    // cleared is kept as the fresh one.
    test('keeps no answer asked for before it was cleared', () async {
      final client = _FakeHttpClient()..body = utf8.encode(_svg(40, 10));
      final fetcher = HttpSirenImageFetcher(createClient: () => client);
      final stale = fetcher.fetch(url);
      fetcher.clear();
      await stale;
      expect(fetcher.fetch(url), isA<Future<SirenImagePayload?>>());
    });
  });

  // Reddens when reloading keeps the fetched images (the first image stays
  // drawn), or when a local SVG is remembered by its path alone (it keeps
  // its first size).
  testWidgets('Reload fetches the images again and reads an edited SVG', (
    tester,
  ) async {
    const url = 'https://example.com/a.svg';
    final client = _FakeHttpClient()..body = utf8.encode(_svg(40, 10));
    final readme = p.join(tempDir.resolveSymbolicLinksSync(), 'README.md');
    final local = File(p.join(tempDir.path, 'local.svg'))
      ..writeAsStringSync(_svg(40, 10));
    File(readme).writeAsStringSync(
      '<img src="$url" alt="Net" width="80" height="80">\n\n'
      '![Local](local.svg)\n',
    );
    late AppState appState;
    await tester.runAsync(() async {
      SharedPreferences.setMockInitialValues({});
      appState = await AppState.create(
        imageFetcher: HttpSirenImageFetcher(createClient: () => client),
      );
      await appState.openFile(readme);
    });
    appState.setRenderedView(true);
    await pumpSirenView(tester, appState);
    await pumpUntilImagesShow(tester, count: 2);
    expect(tester.getSize(_imageBox.last), const Size(40, 10));
    expect(tester.renderObject(_imageBox.first), _paintsImageFill);

    client.status = 404;
    local.writeAsStringSync(_svg(60, 30));
    await tester.runAsync(appState.reloadCurrentFile);
    // The app gives the reloaded file a view of its own.
    await tester.pumpWidget(const SizedBox());
    await pumpSirenView(tester, appState);
    await pumpUntilImagesShow(tester, count: 1);
    expect(find.textContaining('Net'), findsOneWidget);
    expect(find.byIcon(Icons.broken_image_outlined), findsOneWidget);
    expect(tester.getSize(_imageBox), const Size(60, 30));
  });
}

/// An [HttpClient] that answers every request with [status] and [body] and
/// opens no connection.
class _FakeHttpClient implements HttpClient {
  int status = 200;
  List<int> body = const [];
  int requests = 0;

  @override
  Duration? connectionTimeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requests++;
    return _FakeRequest(_FakeResponse(status, body));
  }

  @override
  void close({bool force = false}) {}

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeRequest implements HttpClientRequest {
  _FakeRequest(this._response);

  final HttpClientResponse _response;

  @override
  final HttpHeaders headers = _FakeHeaders();

  @override
  Future<HttpClientResponse> close() async => _response;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeResponse extends StreamView<List<int>>
    implements HttpClientResponse {
  _FakeResponse(this.statusCode, List<int> body)
    : contentLength = body.length,
      super(Stream.value(body));

  @override
  final int statusCode;

  @override
  final int contentLength;

  @override
  final HttpHeaders headers = _FakeHeaders();

  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeHeaders implements HttpHeaders {
  @override
  void set(String name, Object value, {bool preserveHeaderCase = false}) {}

  @override
  String? value(String name) => null;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
