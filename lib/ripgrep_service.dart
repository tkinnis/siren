import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:flutter/services.dart' show rootBundle;
import 'package:path/path.dart' as path;

/// One match in a line.
class Submatch {
  /// The matched text.
  final String text;

  /// Where the match starts, as a UTF-16 offset into
  /// [RipgrepMatch.lineContent].
  final int start;

  /// Where the match ends, exclusive, as a UTF-16 offset into
  /// [RipgrepMatch.lineContent].
  final int end;

  Submatch({required this.text, required this.start, required this.end});

  Map<String, dynamic> toJson() => {'text': text, 'start': start, 'end': end};

  factory Submatch.fromJson(Map<String, dynamic> json) => Submatch(
    text: json['text'] as String,
    start: json['start'] as int,
    end: json['end'] as int,
  );
}

class RipgrepMatch {
  final String filePath;
  final int lineNumber;

  /// The whole line, with its indent and its line ending.
  final String lineContent;

  /// The matches in [lineContent], in line order.
  final List<Submatch> submatches;

  RipgrepMatch({
    required this.filePath,
    required this.lineNumber,
    required this.lineContent,
    required this.submatches,
  });

  Map<String, dynamic> toJson() => {
    'filePath': filePath,
    'lineNumber': lineNumber,
    'lineContent': lineContent,
    'submatches': submatches.map((s) => s.toJson()).toList(),
  };

  factory RipgrepMatch.fromJson(Map<String, dynamic> json) => RipgrepMatch(
    filePath: json['filePath'] as String,
    lineNumber: json['lineNumber'] as int,
    lineContent: json['lineContent'] as String,
    submatches: (json['submatches'] as List)
        .map((s) => Submatch.fromJson(s as Map<String, dynamic>))
        .toList(),
  );
}

class RipgrepService {
  static String? _extractedPath;

  /// Resolves the path to the extracted ripgrep binary.
  /// Extracts the binary from assets to Application Support if it doesn't exist yet.
  static Future<String> getExecutablePath() async {
    if (_extractedPath != null && File(_extractedPath!).existsSync()) {
      return _extractedPath!;
    }

    final home = Platform.environment['HOME']!;
    final supportDir = Directory(
      path.join(home, 'Library', 'Application Support', 'siren'),
    );
    if (!supportDir.existsSync()) {
      supportDir.createSync(recursive: true);
    }

    final targetFile = File(path.join(supportDir.path, 'rg'));

    if (!targetFile.existsSync()) {
      final bytes = await rootBundle.load('assets/bin/rg');
      await targetFile.writeAsBytes(
        bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes),
        flush: true,
      );

      // Apply execute permissions
      await Process.run('chmod', ['+x', targetFile.path]);
    }

    _extractedPath = targetFile.path;
    return _extractedPath!;
  }

  /// Run search query using ripgrep in a background Isolate.
  static Future<List<RipgrepMatch>> search({
    required String query,
    required String directoryPath,
    required Set<String> allowedFiles,
    bool matchCase = false,
    bool wholeWord = false,
    bool useRegex = false,
  }) async {
    if (query.isEmpty || directoryPath.isEmpty) return [];

    // Extract binary on the main isolate first, since background isolates
    // do not have direct access to rootBundle easily.
    final rgPath = await getExecutablePath();

    // Execute in a background isolate to keep UI thread fully responsive.
    return Isolate.run(() async {
      final args = searchArguments(
        query: query,
        directoryPath: directoryPath,
        matchCase: matchCase,
        wholeWord: wholeWord,
        useRegex: useRegex,
      );
      final process = await Process.run(rgPath, args);
      if (process.exitCode != 0 && process.stderr.toString().isNotEmpty) {
        if (process.exitCode != 1) {
          // Exit code 1 means no matches, which is normal
          throw Exception('ripgrep failed: ${process.stderr}');
        }
      }

      return readMatches(process.stdout.toString(), allowedFiles);
    });
  }

  /// The arguments ripgrep gets for a search of [directoryPath].
  static List<String> searchArguments({
    required String query,
    required String directoryPath,
    bool matchCase = false,
    bool wholeWord = false,
    bool useRegex = false,
  }) {
    final List<String> args = ['--json'];

    if (matchCase) {
      args.add('-s');
    } else {
      args.add('-i');
    }

    if (wholeWord) {
      args.add('-w');
    }

    if (!useRegex) {
      args.add('-F');
    }

    // Restrict search to markdown files, matching Siren's focus
    args.addAll(['-g', '*.md', '-g', '*.markdown']);

    // Everything after `--` is text, so a query may start with a dash.
    args.addAll(['--', query, directoryPath]);
    return args;
  }

  /// The matches in [output], what `rg --json` printed, that lie in
  /// [allowedFiles].
  ///
  /// ripgrep counts a submatch's offsets in bytes of the line's UTF-8 text;
  /// this gives them as offsets into the line's string.
  static List<RipgrepMatch> readMatches(
    String output,
    Set<String> allowedFiles,
  ) {
    final List<RipgrepMatch> matches = [];
    final lines = output.split('\n');

    for (final line in lines) {
      if (line.isEmpty) continue;
      try {
        final Map<String, dynamic> json =
            jsonDecode(line) as Map<String, dynamic>;
        if (json['type'] == 'match') {
          final data = json['data'] as Map<String, dynamic>;
          final filePath = data['path']['text'] as String;

          // Only show results for files matching Siren's file indexer (knownFiles)
          if (!allowedFiles.contains(filePath)) continue;

          final lineNumber = data['line_number'] as int;
          final lineContent = data['lines']['text'] as String;
          final submatchesJson = data['submatches'] as List;
          final offsets = _offsetsByByte(lineContent);

          final submatches = submatchesJson.map((m) {
            final submatchMap = m as Map<String, dynamic>;
            return Submatch(
              text: submatchMap['match']['text'] as String,
              start: offsets[submatchMap['start'] as int],
              end: offsets[submatchMap['end'] as int],
            );
          }).toList();

          matches.add(
            RipgrepMatch(
              filePath: filePath,
              lineNumber: lineNumber,
              lineContent: lineContent,
              submatches: submatches,
            ),
          );
        }
      } catch (e) {
        // Ignore individual parsing exceptions
      }
    }

    return matches;
  }

  /// The UTF-16 offset in [line] of every byte offset in its UTF-8 text, its
  /// end included.
  ///
  /// A byte inside a character has the offset of that character's start, so
  /// no offset splits a surrogate pair.
  static List<int> _offsetsByByte(String line) {
    final offsets = <int>[];
    var offset = 0;
    for (final rune in line.runes) {
      final byteCount = switch (rune) {
        < 0x80 => 1,
        < 0x800 => 2,
        < 0x10000 => 3,
        _ => 4,
      };
      for (var i = 0; i < byteCount; i++) {
        offsets.add(offset);
      }
      offset += rune < 0x10000 ? 1 : 2;
    }
    offsets.add(offset);
    return offsets;
  }
}
