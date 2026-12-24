import 'package:markdown_engine_flutter/markdown_engine_flutter.dart';

/// The parse options every Siren surface uses for a Markdown file.
///
/// The rendered view and the outline both parse with [options], so headings,
/// slugs and anchors agree between them.
abstract final class SirenMarkdownOptions {
  /// The link and image policy of a local desktop viewer: web, mail and
  /// `file:` links, relative paths, `#fragment` links, and base64 raster
  /// `data:` images.
  static const MarkdownUrlPolicy urlPolicy = MarkdownUrlPolicy(
    allowedSchemes: <String>{'http', 'https', 'mailto', 'file'},
    allowRelative: true,
    allowFragments: true,
    allowSafeImageDataUrls: true,
  );

  /// GitHub's file rendering ([MarkdownOptions.github]) with every syntax
  /// Siren draws beyond it switched back on.
  ///
  /// GitHub's preset supplies GitHub heading slugs, normalized footnote
  /// labels and sanitized HTML export. On top of it Siren keeps definition
  /// lists, `==highlight==`, `~sub~`, `^sup^`, smart punctuation, `{#id}`
  /// heading ids and `*[ABBR]:` abbreviations; both math syntaxes
  /// ([MarkdownMathSyntax.both]), so GitHub's forms (`$...$`, `$$...$$`,
  /// `` $`...`$ `` and ```` ```math ```` fences) and `\(...\)` / `\[...\]`
  /// are all math, with GitHub's reading taking a span where the forms
  /// overlap; alerts at any depth, so a `[!NOTE]` quote inside a list is an
  /// alert; GitHub's gemoji shortcodes plus the four only the compact table
  /// defines (`:check_mark:`, `:pin:`, `:clock:`, `:info:`), through
  /// [MarkdownEmojiSet.gemojiPlusCompact], so a shortcode GitHub expands
  /// draws as GitHub draws it and those four expand as well; and raw HTML
  /// read by the engine (`resolveHtml: true`) with the engine's tag set
  /// ([MarkdownHtmlTagSet.engine]) in place of GitHub's tag allowlist, so
  /// `<abbr title>` tooltips, `<mark>`, `<u>`, `<small>`, `<cite>`, `<dfn>`,
  /// `<center>` and table `<caption>` draw rather than leaving their text
  /// alone.
  ///
  /// With the HTML read, an HTML block's text is the text it draws: Find in
  /// File in the rendered view searches, and a rendered copy copies, that
  /// text rather than its tags; an HTML heading (`<h1>`) gets an anchor and
  /// an outline entry; an `<img>` with a percentage `width` such as `50%`
  /// takes that share of the content width, and a pixel `height` is the most
  /// an image grows to ([sizeMarkdownImage]). A table keeps its `<caption>`,
  /// which draws centred above it. As on GitHub, attributes outside GitHub's
  /// attribute allowlist are not read: `<div align>` aligns its content, a
  /// `style` such as `text-align: center` does not. A `<video>` is removed
  /// with its content.
  static final MarkdownOptions options =
      const MarkdownOptions.github(urlPolicy: urlPolicy).copyWith(
        definitionLists: true,
        highlight: true,
        subscript: true,
        superscript: true,
        smartPunctuation: true,
        explicitHeadingIds: true,
        abbreviations: true,
        mathSyntax: MarkdownMathSyntax.both,
        alertPlacement: MarkdownAlertPlacement.anyDepth,
        emojiSet: MarkdownEmojiSet.gemojiPlusCompact,
        resolveHtml: true,
        htmlTagSet: MarkdownHtmlTagSet.engine,
      );

  /// The render options of the rendered view, which the code blocks Siren
  /// frames read too.
  ///
  /// Select All and a drag copy the text as it reads on screen, as a browser
  /// copies a rendered page: a soft line break copies as a space.
  static const MarkdownRenderOptions renderOptions = MarkdownRenderOptions(
    copyTextStyle: MarkdownTextStyle.rendered,
  );
}
