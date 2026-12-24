import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:markdown_engine_flutter/markdown_engine_flutter.dart';
// The colours a diagram draws with, which have no public name.
// ignore: implementation_imports
import 'package:markdown_engine_flutter/src/built_in_mermaid.dart'
    show deriveMermaidTheme;
import 'package:siren/code_palette.dart';
import 'package:siren/rendered_view.dart';
import 'package:siren/theme.dart';

import 'support/siren_harness.dart';

/// The least contrast the fill behind inline code has with what it is on, for
/// the code to read as set apart from the text around it.
const double chipMinContrast = 1.10;

/// The least contrast of text with what it is on.
const double textMinContrast = 4.5;

/// Every fill inline code is drawn on in [theme], over the page.
Map<String, Color> _surfaces(MarkdownThemeData theme) {
  final page = theme.effectivePageBackground;
  Color onPage(Color fill) => Color.alphaBlend(fill, page);
  final alerts = theme.alertPalette;
  return <String, Color>{
    'page': page,
    'table header': onPage(theme.effectiveTableHeaderBackground),
    'table stripe': onPage(theme.effectiveTableStripeBackground),
    'quote': onPage(theme.effectiveBlockquoteBackground),
    'note': onPage(alerts.note.background),
    'tip': onPage(alerts.tip.background),
    'important': onPage(alerts.important.background),
    'warning': onPage(alerts.warning.background),
    'caution': onPage(alerts.caution.background),
    'diagram': deriveMermaidTheme(theme).cardBackground,
  };
}

Color _hex(String css) =>
    Color(0xFF000000 | int.parse(css.substring(1), radix: 16));

void main() {
  for (final Brightness brightness in Brightness.values) {
    group('the ${brightness.name} Markdown theme', () {
      final appTheme = brightness == Brightness.dark
          ? SirenTheme.dark
          : SirenTheme.light;
      final colors = appTheme.extension<SirenColors>()!;
      final theme = SirenTheme.markdownTheme(brightness, 14);
      final page = appTheme.scaffoldBackgroundColor;
      final chip = theme.effectiveInlineCodeBackground;
      final metadataCard = Color.alphaBlend(
        theme.codeBackground.withValues(
          alpha: theme.chromeMetrics.frontmatterBackgroundAlpha,
        ),
        page,
      );

      // Reddens when a quote or a table header takes the sidebar's fill, when
      // the bar of a quote takes the accent colour, or when the engine is not
      // told what the page draws on.
      test('draws quotes and table headers on the page', () {
        expect(theme.effectiveBlockquoteBackground.a, 0);
        expect(theme.effectiveTableHeaderBackground.a, 0);
        expect(theme.effectiveBlockquoteBorder, colors.borderColor);
        expect(theme.effectivePageBackground, page);
      });

      // Reddens when marked text takes the fill of a find match: a reader who
      // searches a page with a mark on it could not tell them apart.
      test('tells marked text from a find match', () {
        expect(theme.highlightFill, isNot(theme.findMatchColor));
        expect(theme.highlightFill, isNot(theme.currentFindMatchColor));
        expect(
          contrastOn(theme.foreground, theme.highlightFill, page),
          greaterThanOrEqualTo(textMinContrast),
        );
      });

      // Reddens when inline code takes an opaque fill, which vanishes on a
      // surface of the same colour.
      test('sets inline code apart on every surface', () {
        final engine = brightness == Brightness.dark
            ? const MarkdownThemeData.dark()
            : const MarkdownThemeData.light();
        expect(theme.inlineCodeBackground, engine.inlineCodeBackground);
        for (final MapEntry(key: name, value: surface) in _surfaces(
          theme,
        ).entries) {
          expect(
            contrastOn(Color.alphaBlend(chip, surface), surface),
            greaterThanOrEqualTo(chipMinContrast),
            reason: name,
          );
        }
      });

      // Reddens when muted text is too faint to read on one of the surfaces
      // it draws on, or so strong that it does not read as muted.
      test('draws muted text that is quiet and readable', () {
        final body = contrastOn(theme.foreground, page);
        expect(contrastOn(theme.muted, page), lessThanOrEqualTo(0.6 * body));
        final surfaces = <String, Color>{
          'page': page,
          'code background': Color.alphaBlend(theme.codeBackground, page),
          'metadata card': metadataCard,
          for (final MapEntry(key: name, value: surface) in _surfaces(
            theme,
          ).entries)
            'inline code on $name': Color.alphaBlend(chip, surface),
        };
        for (final MapEntry(key: name, value: surface) in surfaces.entries) {
          expect(
            contrastOn(theme.muted, surface),
            greaterThanOrEqualTo(textMinContrast),
            reason: name,
          );
        }
      });

      // Reddens when links or the labels of the engine's badge and button
      // take the app's primary colour, which is a fill and not a text colour.
      test('draws links and accent labels that are readable', () {
        final chrome = theme.chromeMetrics;
        final accents = <String, (Color, Color)>{
          'link on the page': (theme.effectiveLinkColor, page),
          'link in inline code': (
            theme.effectiveLinkColor,
            Color.alphaBlend(chip, page),
          ),
          'metadata badge': (
            theme.accent,
            Color.alphaBlend(
              theme.accent.withValues(alpha: chrome.frontmatterBadgeFillAlpha),
              metadataCard,
            ),
          ),
          'image button': (
            theme.accent,
            Color.alphaBlend(
              theme.accent.withValues(
                alpha: chrome.imagePlaceholderActionFillAlpha,
              ),
              Color.alphaBlend(theme.codeBackground, page),
            ),
          ),
        };
        for (final MapEntry(key: name, value: (color, fill))
            in accents.entries) {
          expect(
            contrastOn(color, fill),
            greaterThanOrEqualTo(textMinContrast),
            reason: name,
          );
        }
      });

      // Reddens when a code block takes the page's colour.
      test('sets a code block apart from the page', () {
        expect(
          contrastOn(colors.codeBlockBg!, page),
          greaterThanOrEqualTo(1.05),
        );
      });

      // Reddens when the colours a diagram is derived from leave its lines or
      // the fill behind its code too close to its card.
      test('gives a diagram lines and code that stand out', () {
        final diagram = deriveMermaidTheme(theme);
        final card = diagram.cardBackground;
        expect(
          contrastOn(_hex(diagram.palette.line!), card),
          greaterThanOrEqualTo(3),
        );
        expect(
          contrastOn(_hex(diagram.palette.code!), card),
          greaterThanOrEqualTo(chipMinContrast),
        );
      });

      // Reddens when inline code takes a colour of its own instead of the
      // colour of the heading, quote or link it is written in.
      testWidgets('draws inline code in the colour of the text around it', (
        WidgetTester tester,
      ) async {
        final appState = await openSource(
          tester,
          '###### Small `inHeading`\n\n'
          '> Quoted `inQuote`\n\n'
          '[linked `inLink`](https://example.com)\n\n'
          'Body `inBody`\n',
        );
        await pumpSirenView(tester, appState, theme: appTheme);
        final view = find.byType(RenderedView);
        expect(drawnStyle(view, 'inHeading').color, theme.muted);
        expect(drawnStyle(view, 'inQuote').color, theme.muted);
        expect(drawnStyle(view, 'inLink').color, theme.effectiveLinkColor);
        expect(drawnStyle(view, 'inBody').color, theme.foreground);
      });
    });
  }

  // Reddens when a colour of the documentation site, or of the diagrams and
  // formulas drawn for it, differs from the one the app draws in.
  for (final Brightness brightness in Brightness.values) {
    test('the documentation draws in the ${brightness.name} colours', () {
      final isDark = brightness == Brightness.dark;
      final app = isDark ? SirenTheme.dark : SirenTheme.light;
      final colors = app.extension<SirenColors>()!;
      final theme = SirenTheme.markdownTheme(brightness, 14);
      final code = codeRoleStyles(brightness);

      // The value of each `name: colour` in the part of [path] from [start].
      Map<String, Color> colorsOf(String path, String start, String end) {
        final source = File(path).readAsStringSync();
        final from = source.indexOf(start);
        expect(from, isNonNegative, reason: '$path has no $start');
        final part = source.substring(from, source.indexOf(end, from));
        return {
          for (final match in RegExp(
            r"([\w-]+): '?(#[0-9a-f]{6})\b",
          ).allMatches(part))
            match[1]!: _hex(match[2]!),
        };
      }

      final page = colorsOf(
        'docs/index.html',
        'html[data-theme="${brightness.name}"] {',
        '}',
      );
      expect(page, {
        '--theme-color': app.colorScheme.primary,
        '--link-color': theme.linkColor,
        '--heading-color': colors.headingColor,
        '--bg-surface': app.scaffoldBackgroundColor,
        '--bg-surface-container': app.colorScheme.surfaceContainer,
        '--bg-code': colors.codeBg,
        '--bg-code-block': colors.codeBlockBg,
        '--bg-code-block-header': colors.codeBlockHeaderBg,
        '--text-body': app.colorScheme.onSurface,
        '--text-muted': app.colorScheme.onSurfaceVariant,
        '--prose-muted': theme.muted,
        '--border-color': colors.borderColor,
        '--divider-color': colors.divider,
        '--quote-border': theme.blockquoteBorder,
        '--syn-keyword': code[CodeRole.keyword]!.color,
        '--syn-function': code[CodeRole.function]!.color,
        '--syn-string': code[CodeRole.string]!.color,
        '--syn-comment': code[CodeRole.comment]!.color,
        '--syn-number': code[CodeRole.number]!.color,
        '--syn-type': code[CodeRole.type]!.color,
      });

      final math = colorsOf(
        'tool/generate_docs_math.dart',
        '_${brightness.name}MathColors',
        '};',
      );
      expect(math['foreground'], theme.foreground);
      expect(math['accent'], theme.linkColor);
      expect(math['muted'], theme.muted);

      final diagrams = colorsOf(
        'tool/generate_docs_diagrams.dart',
        '_${brightness.name}MermaidPalette',
        ');',
      );
      expect(diagrams['bg'], colors.codeBlockBg);
      expect(diagrams['fg'], theme.foreground);
      expect(diagrams['accent'], theme.linkColor);
      expect(diagrams['muted'], theme.muted);
      expect(diagrams['code'], colors.codeBg);
    });
  }
}
