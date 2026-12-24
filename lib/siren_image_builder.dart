import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:markdown_engine_flutter/markdown_engine_flutter.dart'
    show
        ImageNode,
        MarkdownImageRequest,
        MarkdownImageRequestBuilder,
        MarkdownTheme,
        markdownImageFit,
        sizeMarkdownImage;
import 'package:path/path.dart' as p;
import 'package:vector_graphics/vector_graphics_compat.dart';

import 'image_zoom_dialog.dart';
import 'lru_map.dart';
import 'mermaid_zoom_dialog.dart' show CompiledMermaidBytesLoader;
import 'siren_image_fetcher.dart';
import 'siren_svg.dart';

/// What a drawn image is to assistive technology.
///
/// Outside a live link an image is a node of its own with the image flag,
/// named by its widget's own label. Inside one it is part of the link's one
/// semantics node: the image widget leaves its own semantics out
/// (`excludeFromSemantics: linked`), and the decoded image adds [linkLabel]
/// as a plain label with no image flag. macOS and Windows announce a node
/// holding both the link and the image flag as an image and drop the link.
@immutable
final class _ImageSemantics {
  /// An image outside a link.
  const _ImageSemantics.unlinked() : linked = false, linkLabel = null;

  /// An image inside a live link, adding [linkLabel] to the link's name.
  const _ImageSemantics.linked(this.linkLabel) : linked = true;

  /// An image named [name] ([_ImageSemantics.nameOf]), inside a link when
  /// [linkDestination] is set: it names the link by [name], or adds no name
  /// when [name] is `null` and leaves the link to the rest of its content.
  factory _ImageSemantics.of(String? name, String? linkDestination) =>
      linkDestination == null
      ? const _ImageSemantics.unlinked()
      : _ImageSemantics.linked(name);

  /// The name of the image of [node]: its alt, else its title, each trimmed,
  /// else `null` when both are empty or only whitespace.
  static String? nameOf(ImageNode node) {
    final alt = node.alt.trim();
    if (alt.isNotEmpty) return alt;
    final title = node.title?.trim() ?? '';
    return title.isNotEmpty ? title : null;
  }

  /// Whether the image is inside a live link.
  final bool linked;

  /// The plain label a linked image adds to its link, or `null`.
  final String? linkLabel;

  /// [image], built with `excludeFromSemantics: linked`, as it reads: itself
  /// outside a link, under [linkLabel] inside one.
  Widget named(Widget image) =>
      linked ? Semantics(label: linkLabel, child: image) : image;

  /// The frame builder of an [Image] with an `errorBuilder`: inside a link it
  /// names the image's frames, so the error widget, which [Image] returns
  /// without the frame builder, names itself.
  ImageFrameBuilder? get frameBuilder => linked
      ? (BuildContext context, Widget child, int? frame, bool sync) =>
            named(child)
      : null;
}

/// Renders a browser/GitHub-style broken image fallback that preserves the
/// `alt` text in the surrounding typography (such as inside an `<h1>`).
class _BrokenImageFallback extends StatelessWidget {
  final String? altText;
  final String? semanticsLabel;

  const _BrokenImageFallback({this.altText, this.semanticsLabel});

  @override
  Widget build(BuildContext context) {
    final cleanAlt = altText?.trim() ?? '';
    final label = semanticsLabel?.trim() ?? cleanAlt;
    final inheritedStyle = DefaultTextStyle.of(context).style;
    final iconColor =
        inheritedStyle.color ?? Theme.of(context).colorScheme.onSurfaceVariant;

    // The icon and the alt draw as one run of text, clipped to the image's
    // box as a browser clips them. The label says the alt, so the drawn text
    // is not read a second time.
    return Semantics(
      label: label.isNotEmpty
          ? 'Image failed to load: $label'
          : 'Image failed to load',
      excludeSemantics: true,
      child: cleanAlt.isNotEmpty
          ? Text.rich(
              TextSpan(
                children: [
                  WidgetSpan(
                    alignment: PlaceholderAlignment.middle,
                    child: Icon(
                      Icons.broken_image_outlined,
                      size: (inheritedStyle.fontSize ?? 16.0).clamp(16.0, 28.0),
                      color: iconColor.withValues(alpha: 0.65),
                    ),
                  ),
                  TextSpan(text: ' $cleanAlt'),
                ],
              ),
              style: inheritedStyle,
              overflow: TextOverflow.clip,
            )
          : Icon(
              Icons.broken_image_outlined,
              size: 20,
              color: iconColor.withValues(alpha: 0.65),
            ),
    );
  }
}

/// [child], the picture of [node], in the box and on the fill GitHub gives
/// the image.
Widget _sized(BuildContext context, ImageNode node, Widget child) =>
    sizeMarkdownImage(node, child, theme: MarkdownTheme.of(context));

/// The raster image of [provider], drawn for [node].
///
/// Outside a link a tap opens it in the [ImageZoomDialog] lightbox, titled
/// [title], and the image and its tap are one semantics node.
Widget _rasterImage(
  BuildContext context,
  ImageProvider provider,
  ImageNode node, {
  required String? label,
  required String title,
  required _ImageSemantics semantics,
}) {
  final image = Image(
    image: provider,
    fit: markdownImageFit(node),
    filterQuality: FilterQuality.medium,
    semanticLabel: label,
    excludeFromSemantics: semantics.linked,
    frameBuilder: semantics.frameBuilder,
    errorBuilder: (context, error, stackTrace) =>
        _BrokenImageFallback(altText: node.alt, semanticsLabel: title),
  );
  return _sized(
    context,
    node,
    semantics.linked
        ? image
        : MergeSemantics(
            child: MouseRegion(
              cursor: SystemMouseCursors.zoomIn,
              child: GestureDetector(
                onTap: () => ImageZoomDialog.show(
                  context,
                  imageProvider: provider,
                  title: title,
                ),
                child: image,
              ),
            ),
          ),
  );
}

/// The SVG whose compiled graphic is [graphic], drawn for [node].
///
/// The graphic is laid out at [naturalSize] and scaled into the image's box,
/// so it takes the box a raster image of that size takes.
Widget _vectorImage(
  BuildContext context,
  Uint8List graphic,
  ImageNode node, {
  required Size naturalSize,
  required String label,
  required _ImageSemantics semantics,
}) => _sized(
  context,
  node,
  semantics.named(
    FittedBox(
      fit: markdownImageFit(node),
      child: SizedBox.fromSize(
        size: naturalSize,
        child: createCompatVectorGraphic(
          loader: CompiledMermaidBytesLoader(graphic),
          strategy: RenderingStrategy.picture,
          semanticsLabel: label,
          excludeFromSemantics: semantics.linked,
        ),
      ),
    ),
  ),
);

/// Draws the image of [node] from [networkUrl] or from the SVG [localFile],
/// once it has loaded.
///
/// A network image is an SVG or a raster image by its answer's `Content-Type`
/// and leading bytes, not by its URL. Until it has loaded, the image takes the
/// box its `width` and `height` give it and draws nothing; when it cannot be
/// read or drawn, its alt draws in its place.
class _BrowserSvgImage extends StatefulWidget {
  final SirenImageFetcher fetcher;
  final Uri? networkUrl;
  final File? localFile;
  final ImageNode node;
  final String label;
  final _ImageSemantics semantics;

  const _BrowserSvgImage({
    super.key,
    required this.fetcher,
    this.networkUrl,
    this.localFile,
    required this.node,
    required this.label,
    required this.semantics,
  });

  @override
  State<_BrowserSvgImage> createState() => _BrowserSvgImageState();
}

class _BrowserSvgImageState extends State<_BrowserSvgImage> {
  /// The image to draw, or `null` while it loads and when it failed.
  SirenImagePayload? _image;
  bool _failed = false;

  /// Counts the loads started, so a load whose source a newer load replaced
  /// while it awaited applies nothing: an edit to the image's block keeps
  /// this state and hands it the new source in [didUpdateWidget].
  int _loadGeneration = 0;

  @override
  void initState() {
    super.initState();
    unawaited(_loadImage());
  }

  @override
  void didUpdateWidget(covariant _BrowserSvgImage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.networkUrl != widget.networkUrl ||
        oldWidget.localFile?.path != widget.localFile?.path) {
      unawaited(_loadImage());
    }
  }

  /// Whether the load numbered [generation] is still this image's latest
  /// load, with the state mounted.
  bool _isLatestLoad(int generation) =>
      mounted && generation == _loadGeneration;

  /// Loads the image and draws it: in the same frame when it is loaded and
  /// compiled already, so a row scrolled back into view does not flash.
  Future<void> _loadImage() async {
    final generation = ++_loadGeneration;
    final url = widget.networkUrl;
    final answer = url != null
        ? widget.fetcher.fetch(url)
        : _readLocalSvg(widget.localFile!);
    final SirenImagePayload? image;
    if (answer is Future<SirenImagePayload?>) {
      _show(null, failed: false);
      image = await answer;
      if (!_isLatestLoad(generation)) return;
    } else {
      image = answer;
    }
    final svg = image?.svg;
    if (svg != null && !svg.isCompiled) {
      _show(null, failed: false);
      await svg.compiled;
      if (!_isLatestLoad(generation)) return;
    }
    // An SVG that does not compile has nothing to draw.
    final failed = image == null || (svg != null && svg.graphic == null);
    _show(failed ? null : image, failed: failed);
  }

  void _show(SirenImagePayload? image, {required bool failed}) => setState(() {
    _image = image;
    _failed = failed;
  });

  @override
  Widget build(BuildContext context) {
    final image = _image;
    if (image == null) {
      return _failed
          ? _BrokenImageFallback(
              altText: widget.node.alt,
              semanticsLabel: widget.label,
            )
          : _sized(
              context,
              widget.node,
              widget.semantics.named(const SizedBox.shrink()),
            );
    }
    return switch (image.svg) {
      SirenSvg(:final graphic?, :final naturalSize) => _vectorImage(
        context,
        graphic,
        widget.node,
        naturalSize: naturalSize,
        label: widget.label,
        semantics: widget.semantics,
      ),
      _ => _rasterImage(
        context,
        MemoryImage(image.bytes),
        widget.node,
        label: widget.label,
        title: widget.label,
        semantics: widget.semantics,
      ),
    };
  }
}

/// The local SVGs read last, by path, modified time and length, so a file
/// edited on disk is read and compiled again.
final _localSvgs = LruMap<(String, DateTime, int), SirenImagePayload>(128);

/// The SVG of [file], or `null` when it cannot be read or is empty.
FutureOr<SirenImagePayload?> _readLocalSvg(File file) {
  final FileStat stat;
  try {
    stat = file.statSync();
  } on FileSystemException {
    return null;
  }
  final key = (file.path, stat.modified, stat.size);
  return _localSvgs[key] ??
      () async {
        try {
          final xml = await file.readAsString();
          if (xml.trim().isEmpty) return null;
          return _localSvgs[key] = SirenImagePayload.svg(xml);
        } catch (_) {
          return null;
        }
      }();
}

/// Draws the images of a Markdown document: a local file found beside the
/// document or under the Explorer root, a `data:` image, or a network image
/// the [fetcher] gets.
class SirenImageBuilder {
  final String basePath;
  final String? explorerRootPath;

  /// Gets the document's network images.
  final SirenImageFetcher fetcher;

  const SirenImageBuilder({
    required this.basePath,
    required this.explorerRootPath,
    required this.fetcher,
  });

  static bool _isLocalSvgFile(File file) {
    if (file.path.toLowerCase().endsWith('.svg')) {
      return true;
    }
    try {
      final raf = file.openSync(mode: FileMode.read);
      try {
        final sample = raf.readSync(512);
        return SirenSvg.isSvg(contentType: null, bytes: sample);
      } finally {
        raf.closeSync();
      }
    } catch (_) {
      return false;
    }
  }

  File? _resolveLocalFile(String localPath) {
    final decoded = Uri.decodeComponent(localPath);
    if (decoded.isEmpty) return null;
    final cleanRel = decoded.startsWith('/') ? decoded.substring(1) : decoded;
    final primaryPath = p.normalize(p.join(basePath, decoded));
    final primaryFile = File(primaryPath);
    if (primaryFile.existsSync()) return primaryFile;

    if (explorerRootPath != null && explorerRootPath!.isNotEmpty) {
      final rootCandidate = p.normalize(p.join(explorerRootPath!, cleanRel));
      final rootFile = File(rootCandidate);
      if (rootFile.existsSync()) return rootFile;
    }

    // Walk up ancestor directories (up to 4 levels or repository root) so
    // repo-root-relative paths (e.g. 'assets/images/...') resolve even when a
    // subfolder like 'docs/' is opened as the Explorer workspace root.
    if (basePath.isNotEmpty) {
      String currentDir = p.normalize(p.absolute(basePath));
      for (int depth = 0; depth < 4; depth++) {
        final parentDir = p.dirname(currentDir);
        if (parentDir == currentDir) break;
        currentDir = parentDir;
        final candidate = File(p.normalize(p.join(currentDir, cleanRel)));
        if (candidate.existsSync()) return candidate;
        if (Directory(p.join(currentDir, '.git')).existsSync()) {
          break;
        }
      }
    }
    return null;
  }

  static Uint8List? _decodeSafeDataImage(String destination) {
    final commaIdx = destination.indexOf(',');
    if (commaIdx < 0) return null;
    final header = destination.substring(0, commaIdx).toLowerCase();
    if (!header.contains(';base64')) return null;
    try {
      final payload = destination
          .substring(commaIdx + 1)
          .replaceAll(RegExp(r'\s+'), '');
      return base64Decode(payload);
    } catch (_) {
      return null;
    }
  }

  /// Draws the image of [request], matching [MarkdownImageRequestBuilder].
  ///
  /// Returns `null` for an image the engine refuses under the document's
  /// image policy, so the engine draws its placeholder. An image inside a live
  /// link ([MarkdownImageRequest.linkDestination]) follows the link when
  /// tapped and reads as part of the link's one semantics node, named by its
  /// alt with no image flag; any other raster image opens the
  /// [ImageZoomDialog] lightbox and reads as an image.
  ///
  /// The image is loaded from the node's own destination, trimmed at the
  /// ends: [MarkdownImageRequest.destination] is the policy's view of it, with
  /// every space removed, and a local path such as `<assets/my shot.png>`
  /// keeps its spaces.
  ///
  /// The image takes the box and the fit the engine gives the images it draws
  /// itself, through [sizeMarkdownImage] and [markdownImageFit]. An image that
  /// did not load draws its alt at the alt's own size. The engine places the
  /// image by `align`.
  Widget? build(BuildContext context, MarkdownImageRequest request) {
    if (request.refusal != null) {
      return null;
    }
    return SelectionContainer.disabled(child: _draw(context, request));
  }

  Widget _draw(BuildContext context, MarkdownImageRequest request) {
    final node = request.node;
    final name = _ImageSemantics.nameOf(node);
    final semantics = _ImageSemantics.of(name, request.linkDestination);
    final source = node.destination.trim();
    final uri = Uri.tryParse(source);
    if (uri == null || source.isEmpty) {
      return const SizedBox.shrink();
    }

    // What the lightbox is titled, and what an image drawn by the loader or
    // one that failed reads as: its name, else its file's name.
    final title =
        name ?? (uri.path.isNotEmpty ? p.basename(uri.path) : 'Image');
    Widget broken() =>
        _BrokenImageFallback(altText: node.alt, semanticsLabel: title);
    Widget raster(ImageProvider provider) => _rasterImage(
      context,
      provider,
      node,
      label: name,
      title: title,
      semantics: semantics,
    );

    if (uri.isScheme('http') || uri.isScheme('https')) {
      return _BrowserSvgImage(
        key: ValueKey<String>('network_image_$uri'),
        fetcher: fetcher,
        networkUrl: uri,
        node: node,
        label: title,
        semantics: semantics,
      );
    }
    if (uri.isScheme('data')) {
      final bytes = _decodeSafeDataImage(source);
      return bytes == null ? broken() : raster(MemoryImage(bytes));
    }
    final file = _resolveLocalFile(uri.path);
    if (file == null) return broken();
    if (_isLocalSvgFile(file)) {
      return _BrowserSvgImage(
        fetcher: fetcher,
        localFile: file,
        node: node,
        label: title,
        semantics: semantics,
      );
    }
    return raster(FileImage(file));
  }
}
