import 'dart:async';
import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:markdown_engine_flutter/markdown_engine_flutter.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import 'app_state.dart';
import 'code_highlight.dart';
import 'code_palette.dart';
import 'find_highlight.dart';
import 'mermaid_zoom_dialog.dart';
import 'siren_image_builder.dart';
import 'siren_image_fetcher.dart';
import 'siren_markdown_options.dart';
import 'theme.dart';

class RenderedView extends StatefulWidget {
  final String filePath;
  const RenderedView({super.key, required this.filePath});

  @override
  State<RenderedView> createState() => _RenderedViewState();
}

class _RenderedViewState extends State<RenderedView> {
  final ScrollController _scrollController = ScrollController();
  final MarkdownController _markdownController = MarkdownController();
  StreamSubscription<({int lineNumber, String text})>? _navSubscription;
  AppState? _appState;

  // Held between builds, so a rebuild for a new font size, theme or scroll
  // position hands the engine the delegates it already has.
  SirenImageBuilder? _imageBuilder;
  MarkdownBuilderDelegates? _delegates;

  @override
  void initState() {
    super.initState();
    _restoreScrollPosition();
  }

  @override
  void didUpdateWidget(RenderedView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      _appState?.detachRenderedFindTarget(
        oldWidget.filePath,
        _markdownController,
      );
      _appState?.attachRenderedFindTarget(widget.filePath, _markdownController);
      _restoreScrollPosition();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _navSubscription?.cancel();
    final appState = context.read<AppState>();
    if (!identical(appState, _appState)) {
      _appState?.detachRenderedFindTarget(widget.filePath, _markdownController);
      _appState = appState;
      appState.attachRenderedFindTarget(widget.filePath, _markdownController);
    }
    _navSubscription = appState.navigationStream.listen((event) {
      if (!mounted) return;
      if (event.text.isNotEmpty) {
        unawaited(_navigateToTarget(event.text, event.lineNumber));
      } else {
        unawaited(_markdownController.scrollToLine(event.lineNumber));
      }
    });
  }

  Future<void> _navigateToTarget(String text, int lineNumber) async {
    final direct = await _markdownController.scrollToAnchor(text);
    if (direct || !mounted) return;
    final lowered = text.trim().toLowerCase();
    for (final item in _markdownController.outline) {
      if (item.text.toLowerCase() == lowered) {
        final bySlug = await _markdownController.scrollToAnchor(item.slug);
        if (bySlug || !mounted) return;
        break;
      }
    }
    if (lineNumber >= 1) {
      await _markdownController.scrollToLine(lineNumber);
    }
  }

  void _restoreScrollPosition() {
    final appState = context.read<AppState>();
    final path = widget.filePath;
    final offset = appState.getScrollOffset(path);

    void applyJump() {
      if (!mounted || !_scrollController.hasClients) return;
      final pos = _scrollController.position;
      if (!pos.hasContentDimensions) return;
      final clamped = offset.clamp(pos.minScrollExtent, pos.maxScrollExtent);
      if ((pos.pixels - clamped).abs() > 0.5) {
        _scrollController.jumpTo(clamped);
      }
    }

    if (_scrollController.hasClients &&
        _scrollController.position.hasContentDimensions) {
      applyJump();
    } else {
      WidgetsBinding.instance.addPostFrameCallback((_) => applyJump());
    }
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final appState = context.read<AppState>();
    appState.setScrollOffset(widget.filePath, _scrollController.offset);
  }

  String? _safeExplorerRootPath(AppState appState) {
    try {
      return appState.explorerRootPath;
    } on NoSuchMethodError {
      return null;
    }
  }

  Future<void> _handleTapLink(String destination, String? title) async {
    final uri = Uri.tryParse(destination);
    if (uri == null) return;

    final appState = context.read<AppState>();
    final basePath = p.dirname(widget.filePath);

    if (uri.hasScheme &&
        (uri.scheme == 'http' ||
            uri.scheme == 'https' ||
            uri.scheme == 'mailto')) {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri);
      }
      return;
    }

    if (!uri.hasScheme || uri.scheme == 'file') {
      if (uri.path.isEmpty && uri.fragment.isNotEmpty) {
        unawaited(_markdownController.scrollToAnchor(uri.fragment));
        return;
      }

      final filePath = Uri.decodeComponent(uri.path);
      if (filePath.isEmpty) return;

      var fullPath = p.normalize(p.join(basePath, filePath));
      var file = File(fullPath);
      final explorerRoot = _safeExplorerRootPath(appState);
      if (!file.existsSync() &&
          explorerRoot != null &&
          explorerRoot.isNotEmpty) {
        final rootPath = p.normalize(p.join(explorerRoot, filePath));
        final rootFile = File(rootPath);
        if (rootFile.existsSync()) {
          fullPath = rootPath;
          file = rootFile;
        }
      }
      if (file.existsSync() && FileSystemEntity.isFileSync(fullPath)) {
        await appState.openFile(fullPath);
        if (uri.fragment.isNotEmpty && mounted) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) {
              unawaited(_markdownController.scrollToAnchor(uri.fragment));
            }
          });
        }
      }
    }
  }

  @override
  void dispose() {
    _navSubscription?.cancel();
    _appState?.detachRenderedFindTarget(widget.filePath, _markdownController);
    _markdownController.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final content = context.select<AppState, String>(
      (state) => state.getFileContent(widget.filePath),
    );
    final fontSize = context.select<AppState, double>(
      (state) => state.fontSize,
    );
    final showFrontmatter = context.select<AppState, bool>(
      (state) => state.showFrontmatter,
    );
    final explorerRootPath = context.select<AppState, String?>(
      _safeExplorerRootPath,
    );

    final markdownTheme = SirenTheme.markdownTheme(
      Theme.of(context).brightness,
      fontSize,
    );

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollUpdateNotification) {
          _onScroll();
        }
        return false;
      },
      // Around the view, so an image builder reads the theme the view draws
      // in from its own context.
      child: MarkdownTheme(
        data: markdownTheme,
        child: MarkdownView(
          content,
          options: SirenMarkdownOptions.options,
          controller: _markdownController,
          showFrontmatter: showFrontmatter,
          selectable: true,
          renderOptions: SirenMarkdownOptions.renderOptions,
          padding: const EdgeInsets.symmetric(horizontal: 32.0, vertical: 24.0),
          scrollController: _scrollController,
          delegates: _delegatesFor(
            basePath: p.dirname(widget.filePath),
            explorerRootPath: explorerRootPath,
            fetcher: context.select<AppState, SirenImageFetcher>(
              (appState) => appState.imageFetcher,
            ),
          ),
        ),
      ),
    );
  }

  /// The builders of the view, the same object until [basePath],
  /// [explorerRootPath] or [fetcher] changes.
  MarkdownBuilderDelegates _delegatesFor({
    required String basePath,
    required String? explorerRootPath,
    required SirenImageFetcher fetcher,
  }) {
    final held = _delegates;
    if (held != null &&
        _imageBuilder?.basePath == basePath &&
        _imageBuilder?.explorerRootPath == explorerRootPath &&
        _imageBuilder?.fetcher == fetcher) {
      return held;
    }
    final imageBuilder = _imageBuilder = SirenImageBuilder(
      basePath: basePath,
      explorerRootPath: explorerRootPath,
      fetcher: fetcher,
    );
    return _delegates = MarkdownBuilderDelegates(
      imagePolicy: MarkdownImagePolicy.load,
      autoScrollToAnchors: true,
      onTapLink: _onTapLink,
      imageRequestBuilder: imageBuilder.build,
      codeBlockBuilder: _buildCodeBlock,
      onTapMermaid: _onTapMermaid,
    );
  }

  void _onTapLink(String destination, String? title) =>
      unawaited(_handleTapLink(destination, title));

  static Widget _buildCodeBlock(BuildContext context, CodeBlockNode node) =>
      _CodeBlockView(node: node);

  static void _onTapMermaid(
    BuildContext context,
    MarkdownMermaidDiagram diagram,
  ) => unawaited(MermaidZoomDialog.show(context, diagram: diagram));
}

/// A fenced or indented code block: a language header with a Copy button
/// over the syntax-highlighted code.
///
/// The code is laid out as the engine lays out its own code blocks: a line
/// too wide for the view scrolls sideways, a tab reaches the next stop of
/// eight columns, and Find in File paints its matches in it. The text style
/// around the block (the weight of an enclosing `<b>`, say) applies under the
/// code's own.
class _CodeBlockView extends StatefulWidget {
  final CodeBlockNode node;

  const _CodeBlockView({required this.node});

  @override
  State<_CodeBlockView> createState() => _CodeBlockViewState();
}

class _CodeBlockViewState extends State<_CodeBlockView> {
  // The highlighted code, parsed once per code, language and brightness.
  TextSpan? _codeSpan;
  Brightness? _codeBrightness;

  @override
  void didUpdateWidget(_CodeBlockView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.node.literal != widget.node.literal ||
        oldWidget.node.language != widget.node.language) {
      _codeSpan = null;
    }
  }

  TextSpan _codeSpanFor(String code, String language, Brightness brightness) {
    final held = _codeSpan;
    if (held != null && _codeBrightness == brightness) return held;
    final theme = highlightTheme(brightness);
    _codeBrightness = brightness;
    return _codeSpan = TextSpan(
      // The card paints the fill behind the code.
      style: theme['root'],
      children: highlightedSpans(highlightCode(code, language), theme),
    );
  }

  @override
  Widget build(BuildContext context) {
    final materialTheme = Theme.of(context);
    final sirenColors = materialTheme.extension<SirenColors>();
    final markdownTheme = SirenTheme.markdownTheme(
      materialTheme.brightness,
      context.select<AppState, double>((state) => state.fontSize),
    );
    final literal = widget.node.literal;
    final cleanCode = literal.endsWith('\n')
        ? literal.substring(0, literal.length - 1)
        : literal;
    final language = widget.node.language ?? '';

    final dividerColor =
        sirenColors?.divider ?? materialTheme.colorScheme.outline;
    final codeBlockBg =
        sirenColors?.codeBlockBg ??
        sirenColors?.codeBg ??
        materialTheme.colorScheme.surfaceContainerHighest;
    final headerBg =
        sirenColors?.codeBlockHeaderBg ??
        sirenColors?.sidebarBg ??
        materialTheme.colorScheme.surfaceContainer;
    final iconColor =
        sirenColors?.iconColor ?? materialTheme.colorScheme.onSurfaceVariant;

    return Container(
      margin: const EdgeInsets.symmetric(vertical: 4.0),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(6),
        color: codeBlockBg,
        border: Border.all(color: dividerColor),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SelectionContainer.disabled(
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: 12.0,
                vertical: 6.0,
              ),
              decoration: BoxDecoration(
                color: headerBg,
                border: Border(bottom: BorderSide(color: dividerColor)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  if (language.isNotEmpty)
                    Text(
                      language.toUpperCase(),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        color: iconColor,
                      ),
                    )
                  else
                    const SizedBox(),
                  InkWell(
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: cleanCode));
                      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
                        const SnackBar(
                          content: Text('Code copied to clipboard'),
                          duration: Duration(seconds: 1),
                        ),
                      );
                    },
                    borderRadius: BorderRadius.circular(4),
                    child: Padding(
                      padding: const EdgeInsets.all(4.0),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.copy_rounded, size: 14, color: iconColor),
                          const SizedBox(width: 4),
                          Text(
                            'Copy',
                            style: TextStyle(fontSize: 12, color: iconColor),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          MarkdownHorizontalOverflowBox(
            key: ValueKey<String>('code-block-text-${widget.node.blockId}'),
            theme: markdownTheme,
            showScrollbar:
                SirenMarkdownOptions.renderOptions.horizontalScrollbar,
            padding: const EdgeInsets.all(16),
            child: MarkdownRichText.rich(
              _codeSpanFor(cleanCode, language, materialTheme.brightness),
              style: markdownTheme.codeTextStyle(),
              softWrap: false,
              codeTabStops: true,
            ),
          ),
        ],
      ),
    );
  }
}
