// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import 'app_state.dart';
import 'theme.dart';

class FindInFileBar extends StatefulWidget {
  const FindInFileBar({super.key});

  @override
  State<FindInFileBar> createState() => _FindInFileBarState();
}

class _FindInFileBarState extends State<FindInFileBar> {
  final TextEditingController _controller = TextEditingController();
  final FocusNode _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    final appState = Provider.of<AppState>(context, listen: false);
    _controller.text = appState.findInFileQuery;

    // Request focus on the input field when the bar is shown
    _focusNode.requestFocus();

    _controller.addListener(() {
      if (appState.findInFileQuery != _controller.text) {
        appState.setFindInFileQuery(_controller.text);
      }
    });
  }

  /// Takes over a query set outside the bar, such as the one of a tapped
  /// Global Search result, with the caret after it.
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final query = Provider.of<AppState>(context).findInFileQuery;
    if (_controller.text != query) {
      _controller.value = TextEditingValue(
        text: query,
        selection: TextSelection.collapsed(offset: query.length),
      );
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  /// Moves one match forward, or one back while Shift is held.
  void _stepMatch() {
    final appState = Provider.of<AppState>(context, listen: false);
    if (HardwareKeyboard.instance.isShiftPressed) {
      appState.prevFindMatch();
    } else {
      appState.nextFindMatch();
    }
  }

  /// Steps on Enter and closes the bar on Escape, before the text input sees
  /// either key: a key handled here is never also submitted to the field.
  ///
  /// Both keys belong to the input method while it is composing.
  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final composing = _controller.value.composing;
    if (event is KeyUpEvent || (composing.isValid && !composing.isCollapsed)) {
      return KeyEventResult.ignored;
    }
    switch (event.logicalKey) {
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        _stepMatch();
        return KeyEventResult.handled;
      case LogicalKeyboardKey.escape:
        Provider.of<AppState>(context, listen: false).hideFindInFile();
        return KeyEventResult.handled;
      default:
        return KeyEventResult.ignored;
    }
  }

  /// Steps for an Enter that reaches the field as a submit, which happens
  /// only when [_onKey] left the key alone: an input method that commits its
  /// text on Enter can pass the key on.
  ///
  /// Replaces the field's own handling, which gives up the focus.
  void _onSubmit() {
    _controller.clearComposing();
    _stepMatch();
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final sirenColors = Theme.of(context).extension<SirenColors>()!;

    final matchesCount = appState.findInFileMatchCount;
    final activeIndex = appState.findInFileActiveMatchIndex;
    final countText = matchesCount > 0
        ? '${activeIndex + 1} of $matchesCount'
        : 'No results';

    // The bar is one tap region with its field, so a click on its buttons
    // leaves the field focused.
    return TextFieldTapRegion(
      child: Container(
        height: 38,
        decoration: BoxDecoration(
          color: Theme.of(context).colorScheme.surfaceContainerHigh,
          border: Border(
            bottom: BorderSide(
              color: sirenColors.borderColor ?? Theme.of(context).dividerColor,
              width: 1,
            ),
          ),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 16.0),
        child: Row(
          children: [
            Icon(
              Icons.search,
              size: 16,
              color: sirenColors.iconColor?.withValues(alpha: 0.7),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onKeyEvent: _onKey,
                child: TextField(
                  controller: _controller,
                  focusNode: _focusNode,
                  style: const TextStyle(fontSize: 13),
                  decoration: const InputDecoration(
                    hintText: 'Find in file...',
                    border: InputBorder.none,
                    isDense: true,
                    contentPadding: EdgeInsets.symmetric(vertical: 8),
                  ),
                  onEditingComplete: _onSubmit,
                ),
              ),
            ),
            if (_controller.text.isNotEmpty) ...[
              Text(
                countText,
                style: TextStyle(
                  fontSize: 12,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(width: 8),
              _IconButton(
                icon: Icons.keyboard_arrow_up,
                tooltip: 'Previous Match (Shift+Enter)',
                onPressed: appState.prevFindMatch,
              ),
              _IconButton(
                icon: Icons.keyboard_arrow_down,
                tooltip: 'Next Match (Enter)',
                onPressed: appState.nextFindMatch,
              ),
            ],
            const SizedBox(width: 4),
            _IconButton(
              icon: Icons.close,
              tooltip: 'Close (Esc)',
              onPressed: appState.hideFindInFile,
            ),
          ],
        ),
      ),
    );
  }
}

class _IconButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onPressed;

  const _IconButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  @override
  State<_IconButton> createState() => _IconButtonState();
}

class _IconButtonState extends State<_IconButton> {
  bool _isHovering = false;

  @override
  Widget build(BuildContext context) {
    final sirenColors = Theme.of(context).extension<SirenColors>()!;
    final baseColor =
        sirenColors.iconColor ?? Theme.of(context).iconTheme.color!;

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        onEnter: (_) => setState(() => _isHovering = true),
        onExit: (_) => setState(() => _isHovering = false),
        cursor: SystemMouseCursors.click,
        child: GestureDetector(
          onTap: widget.onPressed,
          child: Container(
            decoration: BoxDecoration(
              color: _isHovering
                  ? baseColor.withValues(alpha: 0.05)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(4),
            ),
            padding: const EdgeInsets.all(4.0),
            child: Icon(
              widget.icon,
              size: 16,
              color: _isHovering ? baseColor : baseColor.withValues(alpha: 0.7),
            ),
          ),
        ),
      ),
    );
  }
}
