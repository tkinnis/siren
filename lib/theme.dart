// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:markdown_engine_flutter/markdown_engine_flutter.dart';

class SirenTheme {
  // Light Theme Tokens
  static const Color _lightBg = Color(0xFFf8f8fc); // --bg-surface
  static const Color _lightSurfaceContainer = Color(
    0xFFe8e8f0,
  ); // --bg-surface-container
  static const Color _lightCodeBg = Color(
    0xFFe8e8f0,
  ); // --bg-code (inline code badge)
  static const Color _lightCodeBlockBg = Color(0xFFf0f0f6); // --bg-code-block
  static const Color _lightCodeBlockHeaderBg = Color(
    0xFFe4e6f0,
  ); // --bg-code-block-header

  static const Color _lightTextBody = Color(0xFF1a1a2e); // --text-body
  static const Color _lightTextMuted = Color(0xFF3a3a52); // --text-muted
  static const Color _lightTextHeading = Color(0xFF2060c0); // --text-heading

  static const Color _lightPrimary = Color(0xFF00a080); // --color-primary
  static const Color _lightBorder = Color(0xFFd0d0e0); // --color-border
  static const Color _lightDivider = Color(0xFFe0e0ec); // --color-divider
  static const Color _lightProseMuted = Color(0xFF5a5a72); // --prose-muted
  static const Color _lightLink = Color(0xFF00634f); // --color-link

  // Dark Theme Tokens
  static const Color _darkBg = Color(0xFF1a1a2e); // --bg-surface
  static const Color _darkSurfaceContainer = Color(
    0xFF0f0f1a,
  ); // --bg-surface-container
  static const Color _darkCodeBg = Color(
    0xFF25253e,
  ); // --bg-code (inline code badge)
  static const Color _darkCodeBlockBg = Color(0xFF141424); // --bg-code-block
  static const Color _darkCodeBlockHeaderBg = Color(
    0xFF1e1e30,
  ); // --bg-code-block-header

  static const Color _darkTextBody = Color(0xFFe0e0f0); // --text-body
  static const Color _darkTextMuted = Color(0xFFc8c8e0); // --text-muted
  static const Color _darkTextHeading = Color(0xFF6bb8ff); // --text-heading

  static const Color _darkPrimary = Color(0xFF00d4aa); // --color-primary
  static const Color _darkBorder = Color(0xFF3d3d5c); // --color-border
  static const Color _darkDivider = Color(0xFF2d2d4a); // --color-divider
  static const Color _darkProseMuted = Color(0xFFa8a8c4); // --prose-muted
  static const Color _darkLink = Color(0xFF00d4aa); // --color-link

  /// Background of every Find in File match, in the rendered and raw views.
  static final Color findMatchColor = Colors.yellow.withValues(alpha: 0.5);

  /// Background of the active Find in File match, in the rendered and raw
  /// views.
  static final Color currentFindMatchColor = Colors.orange.withValues(
    alpha: 0.8,
  );

  static final ThemeData light = _buildLightTheme();
  static final ThemeData dark = _buildDarkTheme();

  static ThemeData _buildLightTheme() {
    final base = ThemeData.light(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: _lightBg,
      colorScheme: base.colorScheme.copyWith(
        primary: _lightPrimary,
        surface: _lightBg,
        onSurface: _lightTextBody,
        onSurfaceVariant: _lightTextMuted,
        outline: _lightBorder,
        surfaceContainer: _lightSurfaceContainer,
      ),
      dividerTheme: const DividerThemeData(color: _lightDivider, thickness: 1),
      textTheme: base.textTheme.apply(
        bodyColor: _lightTextBody,
        displayColor: _lightTextBody,
        fontFamily:
            '.AppleSystemUIFont', // Explicitly prefer system font on macOS
      ),
      iconTheme: const IconThemeData(color: _lightTextBody, size: 20),
      extensions: [
        const SirenColors(
          sidebarBg: _lightSurfaceContainer, // Using container color for sidebar to distinguish
          codeBg: _lightCodeBg,
          codeBlockBg: _lightCodeBlockBg,
          codeBlockHeaderBg: _lightCodeBlockHeaderBg,
          headingColor: _lightTextHeading,
          divider: _lightDivider,
          // Restored mappings
          tabBg: _lightSurfaceContainer,
          activeTabBg: _lightBg,
          borderColor: _lightBorder,
          iconColor: _lightTextBody,
        ),
      ],
    );
  }

  static ThemeData _buildDarkTheme() {
    final base = ThemeData.dark(useMaterial3: true);
    return base.copyWith(
      scaffoldBackgroundColor: _darkBg,
      colorScheme: base.colorScheme.copyWith(
        primary: _darkPrimary,
        surface: _darkBg,
        onSurface: _darkTextBody,
        onSurfaceVariant: _darkTextMuted,
        outline: _darkBorder,
        surfaceContainer: _darkSurfaceContainer,
      ),
      dividerTheme: const DividerThemeData(color: _darkDivider, thickness: 1),
      textTheme: base.textTheme.apply(
        bodyColor: _darkTextBody,
        displayColor: _darkTextBody,
        fontFamily: '.AppleSystemUIFont',
      ),
      iconTheme: const IconThemeData(color: _darkTextBody, size: 20),
      extensions: [
        const SirenColors(
          sidebarBg: _darkSurfaceContainer,
          codeBg: _darkCodeBg,
          codeBlockBg: _darkCodeBlockBg,
          codeBlockHeaderBg: _darkCodeBlockHeaderBg,
          headingColor: _darkTextHeading,
          divider: _darkDivider,
          // Restored mappings
          tabBg: _darkSurfaceContainer,
          activeTabBg: _darkBg,
          borderColor: _darkBorder,
          iconColor: _darkTextBody,
        ),
      ],
    );
  }

  /// The Markdown theme of a document read at [fontSize] in [brightness].
  ///
  /// Its [MarkdownThemeData.codeTextStyle] is the style of all code Siren
  /// draws: inline code, code blocks and the raw view.
  static MarkdownThemeData markdownTheme(
    Brightness brightness,
    double fontSize,
  ) {
    final isDark = brightness == Brightness.dark;
    final theme = isDark ? dark : light;
    final colors = theme.extension<SirenColors>()!;
    final link = isDark ? _darkLink : _lightLink;
    final engineDefaults = isDark
        ? const MarkdownThemeData.dark()
        : const MarkdownThemeData.light();
    return MarkdownThemeData(
      brightness: brightness,
      pageBackground: theme.scaffoldBackgroundColor,
      foreground: theme.colorScheme.onSurface,
      muted: isDark ? _darkProseMuted : _lightProseMuted,
      accent: link,
      linkColor: link,
      codeBackground: colors.codeBg!,
      // Translucent, so inline code stands out from whatever it is written
      // on: the page, a table stripe, an alert or a diagram.
      inlineCodeBackground: engineDefaults.inlineCodeBackground,
      inheritInlineCodeForeground: true,
      border: colors.divider!,
      blockquoteBorder: colors.borderColor!,
      blockquoteBackground: Colors.transparent,
      tableBorder: colors.divider!,
      tableHeaderBackground: Colors.transparent,
      tableStripeBackground: colors.sidebarBg?.withValues(alpha: 0.45),
      // The fill of `==marked==` text, which differs from every find fill.
      highlightFill: isDark ? const Color(0x26bb8009) : const Color(0xFFfff8c5),
      findMatchColor: findMatchColor,
      currentFindMatchColor: currentFindMatchColor,
      alertPalette: isDark
          ? const MarkdownAlertPalette.dark()
          : const MarkdownAlertPalette.light(),
      fontSize: fontSize,
      lineHeight: 1.6,
      codeFontSize: fontSize * 0.9,
      codeLineHeight: 1.45,
      blockSpacing: 12.0,
      h1Scale: 2.25,
      h2Scale: 1.75,
      h3Scale: 1.5,
      h4Scale: 1.25,
      h5Scale: 1.0,
      h6Scale: 0.875,
      headingLineHeight: 1.25,
      fontFamily: theme.textTheme.bodyMedium?.fontFamily,
    );
  }
}

class SirenColors extends ThemeExtension<SirenColors> {
  final Color? sidebarBg;
  final Color? codeBg;
  final Color? codeBlockBg;
  final Color? codeBlockHeaderBg;
  final Color? headingColor;
  final Color? divider;
  // Restored fields for compatibility
  final Color? tabBg;
  final Color? activeTabBg;
  final Color? borderColor;
  final Color? iconColor;

  const SirenColors({
    required this.sidebarBg,
    required this.codeBg,
    this.codeBlockBg,
    this.codeBlockHeaderBg,
    required this.headingColor,
    required this.divider,
    required this.tabBg,
    required this.activeTabBg,
    required this.borderColor,
    required this.iconColor,
  });

  @override
  SirenColors copyWith({
    Color? sidebarBg,
    Color? codeBg,
    Color? codeBlockBg,
    Color? codeBlockHeaderBg,
    Color? headingColor,
    Color? divider,
    Color? tabBg,
    Color? activeTabBg,
    Color? borderColor,
    Color? iconColor,
  }) {
    return SirenColors(
      sidebarBg: sidebarBg ?? this.sidebarBg,
      codeBg: codeBg ?? this.codeBg,
      codeBlockBg: codeBlockBg ?? this.codeBlockBg,
      codeBlockHeaderBg: codeBlockHeaderBg ?? this.codeBlockHeaderBg,
      headingColor: headingColor ?? this.headingColor,
      divider: divider ?? this.divider,
      tabBg: tabBg ?? this.tabBg,
      activeTabBg: activeTabBg ?? this.activeTabBg,
      borderColor: borderColor ?? this.borderColor,
      iconColor: iconColor ?? this.iconColor,
    );
  }

  @override
  SirenColors lerp(ThemeExtension<SirenColors>? other, double t) {
    if (other is! SirenColors) {
      return this;
    }
    return SirenColors(
      sidebarBg: Color.lerp(sidebarBg, other.sidebarBg, t),
      codeBg: Color.lerp(codeBg, other.codeBg, t),
      codeBlockBg: Color.lerp(codeBlockBg, other.codeBlockBg, t),
      codeBlockHeaderBg: Color.lerp(
        codeBlockHeaderBg,
        other.codeBlockHeaderBg,
        t,
      ),
      headingColor: Color.lerp(headingColor, other.headingColor, t),
      divider: Color.lerp(divider, other.divider, t),
      tabBg: Color.lerp(tabBg, other.tabBg, t),
      activeTabBg: Color.lerp(activeTabBg, other.activeTabBg, t),
      borderColor: Color.lerp(borderColor, other.borderColor, t),
      iconColor: Color.lerp(iconColor, other.iconColor, t),
    );
  }
}
