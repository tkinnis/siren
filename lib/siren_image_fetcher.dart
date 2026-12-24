import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'lru_map.dart';
import 'siren_svg.dart';

/// An image as it was read, a raster image or an SVG.
@immutable
final class SirenImagePayload {
  const SirenImagePayload._(this.bytes, this.svg);

  /// The image of [bytes], an SVG or a raster image by [contentType] and the
  /// leading bytes.
  factory SirenImagePayload.of(Uint8List bytes, {String? contentType}) =>
      SirenSvg.isSvg(contentType: contentType, bytes: bytes)
      ? SirenImagePayload._(
          bytes,
          SirenSvg(utf8.decode(bytes, allowMalformed: true)),
        )
      : SirenImagePayload._(bytes, null);

  /// The SVG image of [xml].
  factory SirenImagePayload.svg(String xml) =>
      SirenImagePayload._(Uint8List(0), SirenSvg(xml));

  /// The encoded raster image, when [svg] is `null`.
  final Uint8List bytes;

  /// The SVG, which holds its compiled graphic, or `null` for a raster image.
  final SirenSvg? svg;
}

/// Gets the images a document names by an `http:` or `https:` address.
abstract interface class SirenImageFetcher {
  /// The image at [url], or `null` when there is none.
  ///
  /// An image already fetched is answered at once, not in a future.
  FutureOr<SirenImagePayload?> fetch(Uri url);

  /// Drops every image fetched, so each is fetched again.
  void clear();
}

/// Fetches images over HTTP, as a browser asks for them.
///
/// The 128 images used last are kept. An address that fails is asked again
/// the next time it is drawn.
final class HttpSirenImageFetcher implements SirenImageFetcher {
  /// A fetcher that makes its requests with a client from [createClient].
  HttpSirenImageFetcher({this.createClient = HttpClient.new});

  /// Makes the client of one request.
  final HttpClient Function() createClient;

  static const Duration _timeout = Duration(seconds: 10);
  static const String _userAgent =
      'Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15';
  static const String _accept =
      'image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8';

  final LruMap<Uri, SirenImagePayload> _fetched = LruMap(128);
  final Map<Uri, Future<SirenImagePayload?>> _inFlight = {};

  @override
  FutureOr<SirenImagePayload?> fetch(Uri url) {
    final fetched = _fetched[url];
    if (fetched != null) return fetched;
    final pending = _inFlight[url];
    if (pending != null) return pending;
    late final Future<SirenImagePayload?> request;
    request = _request(url).then((image) {
      // A request that clear() dropped answers its own callers and is not
      // kept.
      if (identical(_inFlight[url], request)) {
        _inFlight.remove(url);
        if (image != null) _fetched[url] = image;
      }
      return image;
    });
    return _inFlight[url] = request;
  }

  @override
  void clear() {
    _fetched.clear();
    _inFlight.clear();
  }

  Future<SirenImagePayload?> _request(Uri url) async {
    final client = createClient()..connectionTimeout = _timeout;
    try {
      final request = await client.getUrl(url).timeout(_timeout);
      request.headers
        ..set(HttpHeaders.userAgentHeader, _userAgent)
        ..set(HttpHeaders.acceptHeader, _accept);
      final response = await request.close().timeout(_timeout);
      if (response.statusCode != HttpStatus.ok) return null;
      final bytes = await consolidateHttpClientResponseBytes(response)
          .timeout(_timeout);
      if (bytes.isEmpty) return null;
      return SirenImagePayload.of(
        bytes,
        contentType: response.headers.value(HttpHeaders.contentTypeHeader),
      );
    } catch (_) {
      return null;
    } finally {
      client.close();
    }
  }
}
