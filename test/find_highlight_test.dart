// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:siren/find_highlight.dart';

void main() {
  group('paintFindRanges', () {
    const red = TextStyle(color: Color(0xFFFF0000));
    const bold = TextStyle(fontWeight: FontWeight.bold);
    const match = Color(0xFFFFFF00);
    const current = Color(0xFFFF8000);
    final spans = <TextSpan>[
      const TextSpan(text: 'ab'),
      const TextSpan(
        style: red,
        children: <TextSpan>[
          TextSpan(text: 'cd'),
          TextSpan(text: 'e\tf', style: bold),
        ],
      ),
    ];

    String text(List<TextSpan> out) => out.map((s) => s.text).join();

    // Reddens when a range crossing span boundaries is not split at them,
    // when a leaf loses its ancestors' style, or when a tab is rewritten.
    test('splits ranges across spans and keeps inherited styles', () {
      final out = paintFindRanges(
        spans,
        <(int, int)>[(1, 3), (5, 7)],
        current: (5, 7),
        matchColor: match,
        currentColor: current,
      );
      expect(text(out), 'abcde\tf');
      expect(
        out
            .map(
              (s) => (
                s.text,
                s.style?.color,
                s.style?.fontWeight,
                s.style?.backgroundColor,
              ),
            )
            .toList(),
        <(String?, Color?, FontWeight?, Color?)>[
          ('a', null, null, null),
          ('b', null, null, match),
          ('c', red.color, null, match),
          ('d', red.color, null, null),
          ('e', red.color, FontWeight.bold, null),
          ('\tf', red.color, FontWeight.bold, current),
        ],
      );
    });

    // Reddens when a match and the current match share one text colour, or
    // when text outside them takes it.
    test('draws painted text in the colour given for its fill', () {
      const onMatch = Color(0xFF000000);
      const onCurrent = Color(0xFFFFFFFF);
      final out = paintFindRanges(
        spans,
        <(int, int)>[(0, 1), (2, 3)],
        current: (2, 3),
        matchColor: match,
        currentColor: current,
        matchForeground: onMatch,
        currentForeground: onCurrent,
      );
      expect(
        [for (final span in out) (span.text, span.style?.color)],
        [
          ('a', onMatch),
          ('b', null),
          ('c', onCurrent),
          ('d', red.color),
          ('e\tf', red.color),
        ],
      );
    });

    test('paints nothing without ranges', () {
      final out = paintFindRanges(
        spans,
        const <(int, int)>[],
        matchColor: match,
        currentColor: current,
      );
      expect(out.every((s) => s.style?.backgroundColor == null), isTrue);
      expect(text(out), 'abcde\tf');
    });
  });
}
