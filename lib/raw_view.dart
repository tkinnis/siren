import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:markdown_engine_flutter/markdown_engine_flutter.dart';
import 'package:provider/provider.dart';

import 'app_state.dart';
import 'code_highlight.dart';
import 'code_palette.dart';
import 'find_highlight.dart';
import 'theme.dart';

class MarkdownRawView extends StatefulWidget {
  final String filePath;
  const MarkdownRawView({super.key, required this.filePath});

  @override
  State<MarkdownRawView> createState() => _MarkdownRawViewState();
}

class _MarkdownRawViewState extends State<MarkdownRawView> {
  /// The space above the first line and below the last one.
  static const double _verticalInset = 24.0;

  final ScrollController _scrollController = ScrollController();
  final GlobalKey _textKey = GlobalKey();
  int _lineCount = 1;
  StreamSubscription? _navSubscription;

  // The highlighted source, kept so a step through the matches repaints them
  // without highlighting the file again.
  ({String content, Brightness brightness, List<TextSpan> spans})? _highlighted;

  @override
  void initState() {
    super.initState();
    _restoreScrollPosition();
  }

  @override
  void didUpdateWidget(MarkdownRawView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.filePath != widget.filePath) {
      _restoreScrollPosition();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _navSubscription?.cancel();
    final appState = context.read<AppState>();
    _navSubscription = appState.navigationStream.listen((event) {
      if (_scrollController.hasClients) {
        _scrollController.animateTo(
          _offsetOfLine(event.lineNumber),
          duration: const Duration(milliseconds: 300),
          curve: Curves.easeInOut,
        );
      }
    });
  }

  /// The scroll offset that puts the top of the source line [lineNumber],
  /// counted from one, a third of the way down the view, or as near as the
  /// ends of the file allow.
  ///
  /// Every line is one strut tall, so the line pitch is the height the text is
  /// laid out in over the number of its lines, whatever the platform's font
  /// and text settings are.
  double _offsetOfLine(int lineNumber) {
    final position = _scrollController.position;
    final text = _textKey.currentContext!.findRenderObject()! as RenderBox;
    final pitch = text.size.height / _lineCount;
    final lineTop = _verticalInset + (lineNumber - 1) * pitch;
    return (lineTop - position.viewportDimension / 3).clamp(
      0.0,
      position.maxScrollExtent,
    );
  }

  void _restoreScrollPosition() {
    final appState = context.read<AppState>();
    final path = widget.filePath;

    // Wait for build to attach client
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scrollController.hasClients) return;

      final pending = appState.pendingScrollTarget;
      if (pending != null) {
        _scrollController.jumpTo(_offsetOfLine(pending.lineNumber));
        appState.clearPendingScrollTarget();
        return;
      }

      final offset = appState.getScrollOffset(path);
      _scrollController.jumpTo(offset);
    });
  }

  void _onScroll() {
    if (!_scrollController.hasClients) return;
    final appState = context.read<AppState>();
    appState.setScrollOffset(widget.filePath, _scrollController.offset);
  }

  @override
  void dispose() {
    _navSubscription?.cancel();
    _scrollController.dispose();
    super.dispose();
  }

  List<TextSpan> _spansFor(String content, Brightness brightness) {
    if (_highlighted
        case (
          content: final held,
          brightness: final heldBrightness,
          :final spans,
        )
        when held == content && heldBrightness == brightness) {
      return spans;
    }
    final spans = highlightedSpans(
      highlightCode(content, 'markdown'),
      highlightTheme(brightness),
    );
    _highlighted = (content: content, brightness: brightness, spans: spans);
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final content = context.select<AppState, String>(
      (state) => state.getFileContent(widget.filePath),
    );
    final fontSize = context.select<AppState, double>(
      (state) => state.fontSize,
    );
    final findRanges = context.select<AppState, List<(int, int)>>(
      (state) => state.isFindInFileVisible
          ? state.findInFileMatchRanges
          : const <(int, int)>[],
    );
    final activeMatchIndex = context.select<AppState, int>(
      (state) => state.findInFileActiveMatchIndex,
    );

    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;

    final background = Theme.of(context).extension<SirenColors>()!.codeBlockBg!;

    final codeStyle = SirenTheme.markdownTheme(
      brightness,
      fontSize,
    ).codeTextStyle(fontSizeOverride: fontSize);
    final gutterStyle = codeStyle.copyWith(
      color: (isDark ? Colors.white : Colors.black).withValues(alpha: 0.4),
    );
    // Gives every line of the text and of the gutter one height, so a line
    // drawn in a fallback font does not move the lines below it away from
    // their numbers.
    final strut = StrutStyle.fromTextStyle(codeStyle, forceStrutHeight: true);

    _lineCount = content.split('\n').length;
    final lineNumbers = List.generate(
      _lineCount,
      (i) => (i + 1).toString(),
    ).join('\n');

    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification is ScrollUpdateNotification) {
          _onScroll();
        }
        return false;
      },
      child: Container(
        color: background,
        constraints: const BoxConstraints.expand(),
        child: SelectionArea(
          child: SingleChildScrollView(
            controller: _scrollController,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Gutter
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16.0,
                    vertical: _verticalInset,
                  ),
                  decoration: BoxDecoration(
                    color: (isDark ? Colors.black : Colors.grey).withValues(
                      alpha: 0.05,
                    ),
                    border: Border(
                      right: BorderSide(
                        color: (isDark ? Colors.white : Colors.black)
                            .withValues(alpha: 0.1),
                      ),
                    ),
                  ),
                  child: SelectionContainer.disabled(
                    child: MarkdownRichText(
                      lineNumbers,
                      style: gutterStyle,
                      strutStyle: strut,
                      textAlign: TextAlign.right,
                    ),
                  ),
                ),
                // Content
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16.0,
                      vertical: _verticalInset,
                    ),
                    child: MarkdownRichText.rich(
                      key: _textKey,
                      TextSpan(
                        style: highlightTheme(brightness)['root'],
                        children: paintFindRanges(
                          _spansFor(content, brightness),
                          findRanges,
                          current:
                              activeMatchIndex >= 0 &&
                                  activeMatchIndex < findRanges.length
                              ? findRanges[activeMatchIndex]
                              : null,
                          matchColor: SirenTheme.findMatchColor,
                          currentColor: SirenTheme.currentFindMatchColor,
                          matchForeground: markdownTextOnFill(
                            fill: SirenTheme.findMatchColor,
                            surface: background,
                          ),
                          currentForeground: markdownTextOnFill(
                            fill: SirenTheme.currentFindMatchColor,
                            surface: background,
                          ),
                        ),
                      ),
                      style: codeStyle,
                      strutStyle: strut,
                      softWrap: false,
                      codeTabStops: true,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
