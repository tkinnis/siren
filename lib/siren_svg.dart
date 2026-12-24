import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:vector_graphics_compiler/vector_graphics_compiler.dart' as vg;

Map<String, String> _parseSvgAttributes(String rawAttributes) {
  final attrRegex = RegExp(
    r'''([a-zA-Z_:][-a-zA-Z0-9_:.]*)\s*(?:=\s*(?:"([^"]*)"|'([^']*)'|([^\s"'=<>`]+)))?''',
  );
  final attrs = <String, String>{};
  for (final match in attrRegex.allMatches(rawAttributes)) {
    final key = match.group(1)!.toLowerCase();
    final val = match.group(2) ?? match.group(3) ?? match.group(4) ?? '';
    attrs[key] = val;
  }
  return attrs;
}

/// An SVG image: its source, its natural size and the vector graphic it
/// compiles to.
///
/// The source is rewritten into SVG 1.1 primitives before it compiles, so an
/// `img.shields.io` badge draws whole: an embedded
/// `data:image/svg+xml;base64,...` `<image>` logo becomes a group, a gradient
/// stop without a `stop-color` is black, and the text under
/// `transform="scale(.1)"` takes the size it is drawn at.
final class SirenSvg {
  /// The SVG of [xml].
  SirenSvg(this.xml);

  /// The source as it was read.
  final String xml;

  /// The size the SVG draws at when nothing else sizes it: its `width` and
  /// `height`, each taken from the `viewBox` when it is missing or a
  /// percentage, else 100 by 20.
  late final Size naturalSize = _naturalSizeOf(_rootAttributes ?? const {});

  late final Map<String, String>? _rootAttributes = switch (_rootSvgRegex
      .firstMatch(xml)) {
    final match? => _parseSvgAttributes(match.group(1) ?? ''),
    null => null,
  };

  /// The compiled graphic, or `null` before [compiled] completes and for a
  /// source that does not compile.
  Uint8List? get graphic => _graphic;
  Uint8List? _graphic;

  /// Whether [compiled] has completed.
  bool get isCompiled => _isCompiled;
  bool _isCompiled = false;

  /// Completes when the source is compiled, which happens once, on a turn of
  /// its own, the first time this is read.
  late final Future<void> compiled = Future<void>(() {
    _graphic = _compile();
    _isCompiled = true;
  });

  Uint8List? _compile() {
    if (_rootAttributes == null) return null;
    for (final source in [normalizedXml, xml]) {
      try {
        return vg.encodeSvg(
          xml: source,
          debugName: 'markdown_svg',
          theme: const vg.SvgTheme(),
          enableClippingOptimizer: false,
          enableMaskingOptimizer: false,
          enableOverdrawOptimizer: false,
        );
      } catch (_) {
        // The rewritten source may not compile where the original does.
      }
    }
    return null;
  }

  /// The source as it is rewritten to compile.
  late final String normalizedXml = _normalize();

  String _normalize() {
    var normalized = _normalizeBadgeTextGroups(xml);
    normalized = _inlineNestedSvgDataImages(normalized);
    normalized = _ensureGradientStopColors(normalized);
    if (_rootAttributes?['viewbox'] == null) {
      normalized = normalized.replaceFirstMapped(
        _rootSvgRegex,
        (m) =>
            '<svg${m.group(1)} viewBox="0 0 '
            '${_formatSvgNum(naturalSize.width)} '
            '${_formatSvgNum(naturalSize.height)}">',
      );
    }
    return normalized;
  }

  static Size _naturalSizeOf(Map<String, String> rootAttributes) {
    var width = _parsePositiveNum(rootAttributes['width']);
    var height = _parsePositiveNum(rootAttributes['height']);
    final box = rootAttributes['viewbox']
        ?.trim()
        .split(RegExp(r'[\s,]+'))
        .map(double.tryParse)
        .toList();
    if (box case [_, _, final double boxWidth, final double boxHeight]
        when boxWidth > 0 && boxHeight > 0) {
      width ??= boxWidth;
      height ??= boxHeight;
    }
    return Size(width ?? 100, height ?? 20);
  }

  /// Determines whether an HTTP response or file payload is SVG XML by
  /// inspecting the MIME `Content-Type` and leading bytes (ignoring URL paths
  /// or file extensions).
  static bool isSvg({required String? contentType, required Uint8List bytes}) {
    if (bytes.isEmpty) return false;

    // Fast path for binary raster magic bytes (PNG, JPEG, GIF, WebP)
    if (bytes.length >= 4) {
      // PNG: 89 50 4E 47
      if (bytes[0] == 0x89 &&
          bytes[1] == 0x50 &&
          bytes[2] == 0x4E &&
          bytes[3] == 0x47) {
        return false;
      }
      // JPEG: FF D8 FF
      if (bytes[0] == 0xFF && bytes[1] == 0xD8 && bytes[2] == 0xFF) {
        return false;
      }
      // GIF: 'GIF8'
      if (bytes[0] == 0x47 &&
          bytes[1] == 0x49 &&
          bytes[2] == 0x46 &&
          bytes[3] == 0x38) {
        return false;
      }
      // WebP: 'RIFF'....'WEBP'
      if (bytes.length >= 12 &&
          bytes[0] == 0x52 &&
          bytes[1] == 0x49 &&
          bytes[2] == 0x46 &&
          bytes[3] == 0x46 &&
          bytes[8] == 0x57 &&
          bytes[9] == 0x45 &&
          bytes[10] == 0x42 &&
          bytes[11] == 0x50) {
        return false;
      }
    }

    final lowerType = (contentType ?? '').toLowerCase();
    if (lowerType.contains('image/svg+xml')) {
      return true;
    }

    final sampleLen = bytes.length > 2048 ? 2048 : bytes.length;
    final head = utf8
        .decode(bytes.sublist(0, sampleLen), allowMalformed: true)
        .replaceFirst('\uFEFF', '')
        .trimLeft();

    if (head.isEmpty) return false;
    if (RegExp(r'^<svg[\s>]', caseSensitive: false).hasMatch(head)) {
      return true;
    }
    if ((head.startsWith('<?xml') ||
            RegExp(r'^<!DOCTYPE\s+svg', caseSensitive: false).hasMatch(head) ||
            head.startsWith('<!--')) &&
        RegExp(r'<svg[\s>]', caseSensitive: false).hasMatch(head) &&
        !RegExp(
          r'<!DOCTYPE\s+html|<html[\s>]',
          caseSensitive: false,
        ).hasMatch(head)) {
      return true;
    }
    return false;
  }

  static final RegExp _rootSvgRegex = RegExp(
    r'<svg\b([^>]*)>',
    caseSensitive: false,
  );
  static final RegExp _nestedImageSvgRegex = RegExp(
    r'<image\b([^>]*?)(?:/>|>[\s\S]*?</image>)',
    caseSensitive: false,
  );
  static final RegExp _innerSvgContentRegex = RegExp(
    r'<svg\b([^>]*)>([\s\S]*?)</svg>',
    caseSensitive: false,
  );
  static final RegExp _stripTitleDescRegex = RegExp(
    r'<(?:title|desc|metadata)\b[^>]*>[\s\S]*?</(?:title|desc|metadata)>',
    caseSensitive: false,
  );
  static final RegExp _stopTagRegex = RegExp(
    r'<stop\b([^>]*?)/?>',
    caseSensitive: false,
  );
  static final RegExp _filterElementRegex = RegExp(
    r'<filter\b[^>]*>[\s\S]*?</filter>',
    caseSensitive: false,
  );
  static final RegExp _filteredTextRegex = RegExp(
    r'<text\b[^>]*\bfilter\s*=\s*(?:"[^"]*"|'
    r"'[^']*')"
    r'[^>]*>[\s\S]*?</text>',
    caseSensitive: false,
  );
  static final RegExp _groupOrTextTokenRegex = RegExp(
    r'<(/?g)\b([^>]*?)(/?)>|<text\b([^>]*)>([\s\S]*?)</text>',
    caseSensitive: false,
  );
  static final RegExp _scaleTransformRegex = RegExp(
    r'^scale\(\s*([0-9.]+)(?:[\s,]+([0-9.]+))?\s*\)$',
    caseSensitive: false,
  );

  static double? _parsePositiveNum(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.trim();
    if (trimmed.isEmpty || trimmed.endsWith('%')) return null;
    final cleaned = trimmed.replaceFirst(
      RegExp(r'(?:px|pt)$', caseSensitive: false),
      '',
    );
    final val = double.tryParse(cleaned);
    return (val != null && val.isFinite && val > 0) ? val : null;
  }

  static String _formatSvgNum(double value) {
    final rounded = (value * 1000).round() / 1000;
    if (rounded == rounded.roundToDouble()) {
      return rounded.round().toString();
    }
    return rounded.toString();
  }

  static String _inlineNestedSvgDataImages(String svg) {
    return svg.replaceAllMapped(_nestedImageSvgRegex, (match) {
      final rawAttrs = match.group(1) ?? '';
      final attrs = _parseSvgAttributes(rawAttrs);
      final href = (attrs['href'] ?? attrs['xlink:href'] ?? '').trim();
      if (!href.toLowerCase().startsWith('data:image/svg+xml')) {
        return match.group(0)!;
      }

      final commaIdx = href.indexOf(',');
      if (commaIdx < 0) return match.group(0)!;
      final header = href.substring(0, commaIdx).toLowerCase();
      final payloadPart = href.substring(commaIdx + 1).trim();

      String decodedSvg;
      try {
        if (header.contains(';base64')) {
          final cleanBase64 = payloadPart.replaceAll(RegExp(r'\s+'), '');
          decodedSvg = utf8.decode(
            base64Decode(cleanBase64),
            allowMalformed: true,
          );
        } else {
          decodedSvg = Uri.decodeFull(payloadPart);
        }
      } catch (_) {
        return match.group(0)!;
      }

      final innerMatch = _innerSvgContentRegex.firstMatch(decodedSvg);
      if (innerMatch == null) return match.group(0)!;

      final innerAttrs = _parseSvgAttributes(innerMatch.group(1) ?? '');
      final innerBody = (innerMatch.group(2) ?? '').replaceAll(
        _stripTitleDescRegex,
        '',
      );
      if (innerBody.trim().isEmpty) return '';

      final x = double.tryParse(attrs['x'] ?? '') ?? 0.0;
      final y = double.tryParse(attrs['y'] ?? '') ?? 0.0;
      final w = _parsePositiveNum(attrs['width']) ?? 14.0;
      final h = _parsePositiveNum(attrs['height']) ?? 14.0;

      double vw = _parsePositiveNum(innerAttrs['width']) ?? 24.0;
      double vh = _parsePositiveNum(innerAttrs['height']) ?? 24.0;
      double vx = 0.0;
      double vy = 0.0;
      final vb = innerAttrs['viewbox'];
      if (vb != null) {
        final parts = vb
            .trim()
            .split(RegExp(r'[\s,]+'))
            .map(double.tryParse)
            .toList();
        if (parts.length == 4 &&
            parts[0] != null &&
            parts[1] != null &&
            parts[2] != null &&
            parts[3] != null &&
            parts[2]! > 0 &&
            parts[3]! > 0) {
          vx = parts[0]!;
          vy = parts[1]!;
          vw = parts[2]!;
          vh = parts[3]!;
        }
      }

      final sx = w / vw;
      final sy = h / vh;
      final transforms = <String>[
        if (x != 0 || y != 0)
          'translate(${_formatSvgNum(x)}, ${_formatSvgNum(y)})',
        if ((sx - 1.0).abs() > 1e-4 || (sy - 1.0).abs() > 1e-4)
          'scale(${_formatSvgNum(sx)}, ${_formatSvgNum(sy)})',
        if (vx != 0 || vy != 0)
          'translate(${_formatSvgNum(-vx)}, ${_formatSvgNum(-vy)})',
      ];

      final groupAttrs = StringBuffer();
      if (transforms.isNotEmpty) {
        groupAttrs.write(' transform="${transforms.join(' ')}"');
      }
      for (final key in const [
        'fill',
        'stroke',
        'stroke-width',
        'stroke-linecap',
        'stroke-linejoin',
      ]) {
        final val = innerAttrs[key];
        if (val != null && val.isNotEmpty) {
          groupAttrs.write(' $key="$val"');
        }
      }
      return '<g$groupAttrs>$innerBody</g>';
    });
  }

  static String? _resolveSvgFontFamily(String? rawFamily) {
    if (rawFamily == null) return null;
    for (final candidate in rawFamily.split(',')) {
      var cleaned = candidate.trim();
      if ((cleaned.startsWith('"') && cleaned.endsWith('"')) ||
          (cleaned.startsWith("'") && cleaned.endsWith("'"))) {
        cleaned = cleaned.substring(1, cleaned.length - 1).trim();
      }
      if (cleaned.isEmpty) continue;
      final lower = cleaned.toLowerCase();
      if (lower == 'sans-serif' ||
          lower == 'serif' ||
          lower == 'monospace' ||
          lower == 'system-ui') {
        continue;
      }
      return cleaned;
    }
    return null;
  }

  static String _normalizeBadgeTextGroups(String svg) {
    final cleaned = svg
        .replaceAll(_filterElementRegex, '')
        .replaceAll(_filteredTextRegex, '');

    final stack =
        <
          ({
            double scaleX,
            double scaleY,
            double? rawFontSize,
            String? fill,
            String? fillOpacity,
            String? textAnchor,
            String? fontFamily,
          })
        >[];

    return cleaned.replaceAllMapped(_groupOrTextTokenRegex, (match) {
      final groupTag = match.group(1);
      if (groupTag != null) {
        if (groupTag.toLowerCase() == '/g') {
          if (stack.isNotEmpty) {
            stack.removeLast();
          }
          return '</g>';
        }

        final groupRawAttrs = match.group(2) ?? '';
        final selfClose = match.group(3) ?? '';
        final groupAttrs = _parseSvgAttributes(groupRawAttrs);
        final parent = stack.isNotEmpty
            ? stack.last
            : (
                scaleX: 1.0,
                scaleY: 1.0,
                rawFontSize: null,
                fill: null,
                fillOpacity: null,
                textAnchor: null,
                fontFamily: null,
              );

        double ownScaleX = 1.0;
        double ownScaleY = 1.0;
        final transformAttr = groupAttrs['transform']?.trim();
        if (transformAttr != null) {
          final scaleMatch = _scaleTransformRegex.firstMatch(transformAttr);
          if (scaleMatch != null) {
            final sx = double.tryParse(scaleMatch.group(1) ?? '');
            final sy = double.tryParse(
              scaleMatch.group(2) ?? scaleMatch.group(1) ?? '',
            );
            if (sx != null && sx > 0 && sy != null && sy > 0) {
              ownScaleX = sx;
              ownScaleY = sy;
              groupAttrs.remove('transform');
            }
          }
        }

        final ownFontSize = _parsePositiveNum(groupAttrs['font-size']);
        if (ownFontSize != null) {
          groupAttrs.remove('font-size');
        }

        final resolvedFamily = _resolveSvgFontFamily(groupAttrs['font-family']);
        if (resolvedFamily != null) {
          groupAttrs['font-family'] = resolvedFamily;
        }

        final nextFrame = (
          scaleX: parent.scaleX * ownScaleX,
          scaleY: parent.scaleY * ownScaleY,
          rawFontSize: ownFontSize ?? parent.rawFontSize,
          fill: groupAttrs['fill'] ?? parent.fill,
          fillOpacity: groupAttrs['fill-opacity'] ?? parent.fillOpacity,
          textAnchor: groupAttrs['text-anchor'] ?? parent.textAnchor,
          fontFamily: resolvedFamily ?? parent.fontFamily,
        );

        if (selfClose != '/') {
          stack.add(nextFrame);
        }

        final attrBuf = StringBuffer();
        groupAttrs.forEach((k, v) {
          attrBuf.write(' $k="$v"');
        });
        return '<g$attrBuf$selfClose>';
      }

      final textRawAttrs = match.group(4) ?? '';
      final textContent = match.group(5) ?? '';
      final textAttrs = _parseSvgAttributes(textRawAttrs);
      final frame = stack.isNotEmpty
          ? stack.last
          : (
              scaleX: 1.0,
              scaleY: 1.0,
              rawFontSize: null,
              fill: null,
              fillOpacity: null,
              textAnchor: null,
              fontFamily: null,
            );

      double ownScaleX = 1.0;
      double ownScaleY = 1.0;
      final transformAttr = textAttrs['transform']?.trim();
      if (transformAttr != null) {
        final scaleMatch = _scaleTransformRegex.firstMatch(transformAttr);
        if (scaleMatch != null) {
          final sx = double.tryParse(scaleMatch.group(1) ?? '');
          final sy = double.tryParse(
            scaleMatch.group(2) ?? scaleMatch.group(1) ?? '',
          );
          if (sx != null && sx > 0 && sy != null && sy > 0) {
            ownScaleX = sx;
            ownScaleY = sy;
            textAttrs.remove('transform');
          }
        }
      }

      final effScaleX = frame.scaleX * ownScaleX;
      final effScaleY = frame.scaleY * ownScaleY;

      final baseFontSize =
          _parsePositiveNum(textAttrs['font-size']) ?? frame.rawFontSize;
      if (baseFontSize != null) {
        textAttrs['font-size'] = _formatSvgNum(baseFontSize * effScaleY);
      }

      if (effScaleX != 1.0 || effScaleY != 1.0) {
        final xVal = double.tryParse(textAttrs['x'] ?? '');
        final yVal = double.tryParse(textAttrs['y'] ?? '');
        if (xVal != null) {
          textAttrs['x'] = _formatSvgNum(xVal * effScaleX);
        }
        if (yVal != null) {
          textAttrs['y'] = _formatSvgNum(yVal * effScaleY);
        }
      }

      textAttrs.remove('textlength');
      textAttrs.remove('lengthadjust');
      textAttrs.remove('filter');

      if (!textAttrs.containsKey('fill') && frame.fill != null) {
        textAttrs['fill'] = frame.fill!;
      }
      if (!textAttrs.containsKey('fill-opacity') && frame.fillOpacity != null) {
        textAttrs['fill-opacity'] = frame.fillOpacity!;
      }
      if (!textAttrs.containsKey('text-anchor') && frame.textAnchor != null) {
        textAttrs['text-anchor'] = frame.textAnchor!;
      }
      final textFamily =
          _resolveSvgFontFamily(textAttrs['font-family']) ?? frame.fontFamily;
      if (textFamily != null) {
        textAttrs['font-family'] = textFamily;
      }

      final attrBuf = StringBuffer();
      textAttrs.forEach((k, v) {
        attrBuf.write(' $k="$v"');
      });
      return '<text$attrBuf>$textContent</text>';
    });
  }

  static String _ensureGradientStopColors(String svg) {
    if (!svg.contains('<stop')) return svg;
    return svg.replaceAllMapped(_stopTagRegex, (match) {
      final rawAttrs = match.group(1) ?? '';
      if (RegExp(
        r'\bstop-color\s*=',
        caseSensitive: false,
      ).hasMatch(rawAttrs)) {
        return match.group(0)!;
      }
      final full = match.group(0)!;
      if (full.endsWith('/>')) {
        return '<stop$rawAttrs stop-color="#000000"/>';
      }
      return '<stop$rawAttrs stop-color="#000000">';
    });
  }
}
