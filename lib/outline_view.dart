import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:markdown_engine_flutter/markdown_engine_flutter.dart'
    show
        MarkdownDocument,
        MarkdownDocumentFacet,
        MarkdownDocumentReader,
        MarkdownOutlineItem;
import 'package:provider/provider.dart';

import 'app_state.dart';
import 'siren_markdown_options.dart';

/// The heading hierarchy of the active document, taken from the engine's
/// outline facet ([MarkdownDocument.outline]) with the slugs the rendered view
/// resolves anchors with.
///
/// A [MarkdownDocumentReader] parses the document once per change of its
/// text, on a background isolate when the text is long, and resolves the
/// outline and heading slugs there too. Until the parse of the current text
/// arrives the list is empty, so it never shows another file's headings.
///
/// Every outline item is a row, as GitHub's Outline lists every heading of
/// a file. A row shows its heading's text on one line ([outlineRowText]),
/// and a heading with no text, such as an HTML heading that holds only an
/// image, shows [untitledHeadingLabel] where GitHub's row is blank.
class OutlineView extends StatefulWidget {
  const OutlineView({super.key});

  @override
  State<OutlineView> createState() => _OutlineViewState();
}

class _OutlineViewState extends State<OutlineView> {
  final MarkdownDocumentReader _reader = MarkdownDocumentReader(
    resolveInBackground: const <MarkdownDocumentFacet>{
      MarkdownDocumentFacet.outline,
      MarkdownDocumentFacet.headingSlugs,
    },
  );
  late AppState _appState;
  String _content = '';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _appState = Provider.of<AppState>(context);
    final content = _appState.currentContent;
    if (content != _content) {
      _content = content;
      unawaited(_reader.update(content, options: SirenMarkdownOptions.options));
    }
  }

  @override
  void dispose() {
    _reader.dispose();
    super.dispose();
  }

  Widget _message(BuildContext context, String text) {
    return Center(
      child: Text(
        text,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_content.isEmpty) {
      return _message(context, 'No content');
    }

    return ValueListenableBuilder<MarkdownDocument>(
      valueListenable: _reader,
      builder: (context, document, _) {
        if (document.source != _content) {
          return const SizedBox.shrink();
        }
        final outlineItems = document.outline;
        if (outlineItems.isEmpty) {
          return _message(context, 'No headings found');
        }
        return ListView.builder(
          itemCount: outlineItems.length,
          itemBuilder: (context, index) {
            final item = outlineItems[index];
            return _HoverableOutlineItem(
              item: item,
              onTap: () => _appState.scrollTo(item.line, item.slug),
            );
          },
        );
      },
    );
  }
}

/// The label of an Outline row whose heading has no text.
const String untitledHeadingLabel = 'Untitled heading';

/// The one line an Outline row shows for a heading whose outline text is
/// [text]: each run of whitespace, such as the line break a `<br>` or a
/// multi-line HTML heading leaves, becomes one space, as a browser draws the
/// heading, and the ends are trimmed. Empty for a heading with no text.
String outlineRowText(String text) =>
    text.replaceAll(_whitespaceRun, ' ').trim();

final RegExp _whitespaceRun = RegExp(r'\s+');

class _HoverableOutlineItem extends StatefulWidget {
  final MarkdownOutlineItem item;
  final VoidCallback onTap;

  const _HoverableOutlineItem({required this.item, required this.onTap});

  @override
  State<_HoverableOutlineItem> createState() => _HoverableOutlineItemState();
}

class _HoverableOutlineItemState extends State<_HoverableOutlineItem> {
  bool _isHovering = false;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Theme.of(context).colorScheme;
    final text = outlineRowText(widget.item.text);
    final untitled = text.isEmpty;
    return MouseRegion(
      onEnter: (_) => setState(() => _isHovering = true),
      onExit: (_) => setState(() => _isHovering = false),
      cursor: SystemMouseCursors.click,
      child: GestureDetector(
        onTap: widget.onTap,
        child: Container(
          color: _isHovering
              ? colorScheme.onSurface.withValues(alpha: 0.05)
              : null,
          padding: EdgeInsets.only(
            left: 12.0 + (widget.item.level - 1) * 16.0,
            top: 8,
            bottom: 8,
            right: 12,
          ),
          child: Text(
            untitled ? untitledHeadingLabel : text,
            style: TextStyle(
              fontSize: 13,
              fontStyle: untitled ? FontStyle.italic : null,
              color: untitled
                  ? colorScheme.onSurfaceVariant
                  : colorScheme.onSurface,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ),
    );
  }
}
