import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_engine/markdown_engine.dart'
    show AlignedBlockNode, HtmlRenderer, TableNode;
import 'package:markdown_engine_flutter/markdown_engine_flutter.dart';
import 'package:siren/siren_markdown_options.dart';

/// One document holding every syntax Siren draws on top of GitHub's file
/// rendering, plus two that only GitHub's preset brings and two it leaves
/// out.
const String _sample = r'''# Title

==marked== H~2~O x^2^ "quoted" -- dash

Term
: Definition

## Custom {#custom-id}

*[HTML]: Hyper Text Markup Language

HTML abbreviation.

Inline \(a+b\) math.

- item

  > [!NOTE]
  > Nested alert.

Emoji :check_mark: :pin: :clock: :info: :smiley: :rocket:

<h1 align="center">Html Heading</h1>

Raw <abbr title="Tooltip Text">ABT</abbr> and <mark>raw mark</mark>.

## Straße
''';

/// Every math form [SirenMarkdownOptions.options] reads: inline `\(...\)`,
/// `$...$` and `$$...$$`, then a `\[...\]` display block and a ```` ```math ````
/// fence.
const String _mathSample = r'''Inline \(a+b\), $c$ and $$d$$.

\[
e
\]

```math
f
```
''';

void main() {
  final MarkdownDocument doc = const MarkdownEngine().parse(
    _sample,
    options: SirenMarkdownOptions.options,
  );
  final String html = doc.toHtml();

  group('SirenMarkdownOptions keeps every syntax Siren draws', () {
    // Each expectation reddens when its flag is dropped from the copyWith in
    // SirenMarkdownOptions.options.
    test('highlight (==text==)', () {
      expect(html, contains('<mark>marked</mark>'));
    });
    test('subscript (~text~)', () {
      expect(html, contains('<sub>2</sub>'));
    });
    test('superscript (^text^)', () {
      expect(html, contains('<sup>2</sup>'));
    });
    test('smart punctuation', () {
      expect(html, contains('“quoted”'));
      expect(html, contains('– dash'));
    });
    test('definition lists', () {
      expect(html, contains('<dt>Term</dt>'));
      expect(html, contains('<dd>Definition</dd>'));
    });
    // The HTML export prefixes every id with `user-content-`, as GitHub's
    // does when the HTML is read; the anchor a `#custom-id` link reaches is
    // the outline's slug.
    test('explicit heading ids ({#id})', () {
      final MarkdownOutlineItem custom = doc.outline.singleWhere(
        (MarkdownOutlineItem item) => item.text == 'Custom',
      );
      expect(custom.slug, 'custom-id');
      expect(html, contains('id="user-content-custom-id"'));
    });
    test('abbreviations (*[ABBR]:)', () {
      expect(html, contains('<abbr title="Hyper Text Markup Language">'));
    });
    test(r'engine math delimiters (\(...\))', () {
      expect(html, contains(r'<span class="math math-inline">$a+b$</span>'));
    });
    // Reddens when mathSyntax is MarkdownMathSyntax.engine (the ```math
    // fence stays a code block and `$$d$$` inline stays text) or
    // MarkdownMathSyntax.github (`\(...\)` and `\[...\]` stay literal text).
    test(r'GitHub math forms beside \(...\) and \[...\]', () {
      final String mathHtml = const MarkdownEngine()
          .parse(_mathSample, options: SirenMarkdownOptions.options)
          .toHtml();
      expect(
        RegExp(r'<span class="math math-inline">\$([^$<]*)\$</span>')
            .allMatches(mathHtml)
            .map((RegExpMatch m) => m.group(1)),
        <String>['a+b', 'c', 'd'],
      );
      expect(
        RegExp(r'<div class="math math-display">\$\$\s*([^$<]*?)\s*\$\$</div>')
            .allMatches(mathHtml)
            .map((RegExpMatch m) => m.group(1)),
        <String>['e', 'f'],
      );
    });
    test('alerts at any depth', () {
      expect(html, contains('markdown-alert-note'));
    });
    // Reddens when htmlTagSet is MarkdownHtmlTagSet.github: resolving the
    // HTML applies GitHub's tag allowlist, which drops `<abbr>` and `<mark>`
    // and keeps their text.
    test('the engine\'s HTML tags beyond GitHub\'s allowlist', () {
      expect(html, contains('<abbr title="Tooltip Text">ABT</abbr>'));
      expect(html, contains('<mark>raw mark</mark>'));
    });
    // Reddens when resolveHtml is false (the outline lists Markdown headings
    // only).
    test('an outline entry and anchor for an HTML heading', () {
      final MarkdownOutlineItem heading = doc.outline.singleWhere(
        (MarkdownOutlineItem item) => item.text == 'Html Heading',
      );
      expect(heading.slug, 'html-heading');
    });
    // Reddens when emojiSet is MarkdownEmojiSet.compact (`:smiley:`, outside
    // the 40-entry table, stays typed) or MarkdownEmojiSet.gemoji (the four
    // compact-only codes stay typed). `:rocket:` is in both tables.
    test('gemoji plus the compact-only shortcodes', () {
      expect(
        html,
        contains(
          'Emoji \u2714\uFE0F \u{1F4CC} \u{1F550} \u2139\uFE0F '
          '\u{1F603} \u{1F680}',
        ),
      );
    });
  });

  group('SirenMarkdownOptions reads raw HTML with the engine\'s tag set', () {
    List<MarkdownBlockNode> resolved(String source) {
      final MarkdownDocument html = const MarkdownEngine().parse(
        source,
        options: SirenMarkdownOptions.options,
      );
      return html.blocks.whereType<HtmlBlockNode>().single.resolvedBlocks;
    }

    // Pins what docs/markdown-guide.md says: a table's `<caption>` is drawn
    // centred above the table, as a browser draws it on GitHub. Reddens when
    // htmlTagSet is MarkdownHtmlTagSet.github, which leaves the caption out of
    // the table.
    test('a table caption belongs to its table', () {
      final List<MarkdownBlockNode> blocks = resolved(
        '<table>\n<caption>Cap</caption>\n<tr><td>a</td></tr>\n</table>\n',
      );
      final TableNode table = blocks.single as TableNode;
      expect(const HtmlRenderer().render(table.captions.single), 'Cap\n');
    });

    // Reddens when htmlTagSet is MarkdownHtmlTagSet.github: `<center>`
    // resolves to an unaligned paragraph.
    test('<center> centres its content', () {
      final AlignedBlockNode centred =
          resolved('<center>Mid</center>\n').single as AlignedBlockNode;
      expect(centred.alignment, TableAlignment.center);
    });

    // Pins what docs/markdown-guide.md says: a `style` attribute is not read,
    // as on GitHub, which removes it; `align` is. Reddens when resolveHtml is
    // false, which centres a `text-align: center` style.
    test('a style attribute does not align a block; align does', () {
      expect(
        (resolved('<div style="text-align:center">Styled</div>\n').single
                as AlignedBlockNode)
            .alignment,
        TableAlignment.none,
      );
      expect(
        (resolved('<div align="right">Right</div>\n').single
                as AlignedBlockNode)
            .alignment,
        TableAlignment.right,
      );
    });
  });

  group('SirenMarkdownOptions takes GitHub file rendering', () {
    // Reddens when the options are built from MarkdownOptions() instead of
    // MarkdownOptions.github().
    test('GitHub heading slugs (lowercased, not case-folded)', () {
      expect(
        doc.outline.map((MarkdownOutlineItem item) => item.slug),
        containsAllInOrder(<String>['title', 'custom-id', 'stra\u00DFe']),
      );
    });
    // Pins what docs/markdown-guide.md and docs/features.md say: a heading
    // that contains a shortcode slugs from the code's name, as GitHub does,
    // whichever emoji it draws. Reddens when headingSlugStyle is not
    // MarkdownSlugStyle.github, which slugs from the emoji.
    test('a heading containing a shortcode slugs from its name', () {
      final MarkdownDocument emojiHeadings = const MarkdownEngine().parse(
        '## :pin: Notes\n\n## :rocket: Launch\n\n## Notes :pin:\n',
        options: SirenMarkdownOptions.options,
      );
      expect(
        emojiHeadings.outline.map((MarkdownOutlineItem item) => item.slug),
        <String>['pin-notes', 'rocket-launch', 'notes-pin'],
      );
    });
  });
}
