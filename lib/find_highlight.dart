import 'dart:math' as math;

import 'package:flutter/painting.dart';
import 'package:highlighter/highlighter.dart' show Node;

/// The spans of highlighted code: the text of [nodes], styled from [theme] by
/// class name.
///
/// The spans hold the nodes' text as it is, so an offset into the code is an
/// offset into the spans for [paintFindRanges].
List<TextSpan> highlightedSpans(
  List<Node> nodes,
  Map<String, TextStyle> theme,
) {
  TextSpan convert(Node node) {
    final className = node.className;
    final style = className == null ? null : theme[className];
    if (node.value != null) {
      return TextSpan(text: node.value, style: style);
    }
    return TextSpan(
      style: style,
      children: <TextSpan>[...?node.children?.map(convert)],
    );
  }

  return <TextSpan>[for (final node in nodes) convert(node)];
}

/// Returns [spans] flattened into styled leaves, with [ranges] (`[start,
/// end)` offsets into their text, sorted and not overlapping) painted in
/// [matchColor] and [current] in [currentColor], their text in
/// [matchForeground] and [currentForeground] where given.
///
/// Each leaf's style is merged down from its ancestors, so the result draws
/// the same as [spans] under the same root style. A range may cross any
/// number of spans.
List<TextSpan> paintFindRanges(
  List<TextSpan> spans,
  List<(int, int)> ranges, {
  (int, int)? current,
  required Color matchColor,
  required Color currentColor,
  Color? matchForeground,
  Color? currentForeground,
}) {
  final out = <TextSpan>[];
  var offset = 0;
  var rangeIndex = 0;

  void emit(
    String text,
    TextStyle? style, [
    Color? background,
    Color? foreground,
  ]) {
    if (text.isEmpty) return;
    out.add(
      TextSpan(
        text: text,
        style: background == null
            ? style
            : (style ?? const TextStyle()).copyWith(
                backgroundColor: background,
                color: foreground,
              ),
      ),
    );
  }

  void leaf(String text, TextStyle? style) {
    final start = offset;
    final end = start + text.length;
    var at = start;
    while (rangeIndex < ranges.length && ranges[rangeIndex].$2 <= at) {
      rangeIndex++;
    }
    var r = rangeIndex;
    while (at < end) {
      if (r >= ranges.length || ranges[r].$1 >= end) {
        emit(text.substring(at - start), style);
        break;
      }
      final (rs, re) = ranges[r];
      if (rs > at) {
        emit(text.substring(at - start, rs - start), style);
        at = rs;
      }
      final stop = math.min(re, end);
      final isCurrent = ranges[r] == current;
      emit(
        text.substring(at - start, stop - start),
        style,
        isCurrent ? currentColor : matchColor,
        isCurrent ? currentForeground : matchForeground,
      );
      at = stop;
      if (re <= end) r++;
    }
    offset = end;
  }

  void visit(TextSpan span, TextStyle? inherited) {
    final style = inherited == null
        ? span.style
        : (span.style == null ? inherited : inherited.merge(span.style));
    final text = span.text;
    if (text != null) leaf(text, style);
    for (final child in span.children ?? const <InlineSpan>[]) {
      if (child is TextSpan) visit(child, style);
    }
  }

  for (final span in spans) {
    visit(span, null);
  }
  return out;
}
