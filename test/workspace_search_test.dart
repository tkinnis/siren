import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:siren/app_state.dart';
import 'package:siren/find_in_file_bar.dart';
import 'package:siren/global_search_view.dart';
import 'package:siren/ripgrep_service.dart';
import 'package:siren/theme.dart';

import 'support/siren_harness.dart';

/// The matches [RipgrepService.readMatches] reads from what the bundled
/// ripgrep prints for a search of a file holding [source].
///
/// [query] is literal unless [useRegex] is `true`.
Future<List<RipgrepMatch>> searchSource(
  String source,
  String query, {
  bool useRegex = false,
}) async {
  final directory = Directory.systemTemp.createTempSync('siren_search_');
  try {
    final filePath = p.join(directory.path, 'search.md');
    File(filePath).writeAsStringSync(source);
    final result = await Process.run(
      p.absolute('assets', 'bin', 'rg'),
      RipgrepService.searchArguments(
        query: query,
        directoryPath: directory.path,
        useRegex: useRegex,
      ),
    );
    expect(result.stderr, isEmpty);
    return RipgrepService.readMatches(result.stdout as String, {filePath});
  } finally {
    directory.deleteSync(recursive: true);
  }
}

void main() {
  group('RipgrepService.readMatches', () {
    Future<List<Submatch>> submatchesOf(
      String line,
      String query, {
      bool useRegex = false,
    }) async {
      final match = (await searchSource(
        line,
        query,
        useRegex: useRegex,
      )).single;
      expect(match.lineContent, line);
      // Every submatch names its own text, whatever comes before it.
      for (final submatch in match.submatches) {
        expect(
          line.substring(submatch.start, submatch.end),
          submatch.text,
          reason: line,
        );
      }
      return match.submatches;
    }

    List<(int, int)> ranges(List<Submatch> submatches) => [
      for (final submatch in submatches) (submatch.start, submatch.end),
    ];

    // Reddens when ripgrep's byte offsets are used as string offsets, or when
    // characters of 2, 3 or 4 bytes are counted as one byte length: each line
    // has one of them before, between or inside its matches.
    test('gives offsets into the line for text of any byte length', () async {
      expect(ranges(await submatchesOf('a needle\n', 'needle')), [(2, 8)]);
      expect(ranges(await submatchesOf('é needle\n', 'needle')), [(2, 8)]);
      expect(ranges(await submatchesOf('日本 needle\n', 'needle')), [(3, 9)]);
      expect(ranges(await submatchesOf('😀 needle\n', 'needle')), [(3, 9)]);
      expect(ranges(await submatchesOf('é日😀x é日😀x\n', 'é日😀x')), [
        (0, 5),
        (6, 11),
      ]);
      expect(
        ranges(
          await submatchesOf('needle é needle 日 needle 😀 needle\n', 'needle'),
        ),
        [(0, 6), (9, 15), (18, 24), (28, 34)],
      );
    });

    // Reddens when the line's ending is dropped before the offsets are
    // converted: the match covers the carriage return.
    test('keeps a CRLF ending in the line and in a match of it', () async {
      expect(ranges(await submatchesOf('é needle\r\n', 'needle')), [(2, 8)]);
      expect(
        ranges(
          await submatchesOf('é needle\r\n', r'needle\s*', useRegex: true),
        ),
        [(2, 9)],
      );
    });

    // Reddens when an offset inside a character maps between the two halves
    // of its surrogate pair instead of to its start: `\B` without Unicode
    // matches empty between the four bytes of the emoji.
    test('an offset never splits a surrogate pair', () async {
      expect(
        ranges(await submatchesOf('a😀b\n', r'(?-u:\B)', useRegex: true)),
        [(1, 1), (1, 1), (1, 1)],
      );
    });

    // Reddens when ripgrep reads a query that starts with a dash as an option,
    // which it does without a `--` before the query.
    test('finds a query that starts with a dash', () async {
      expect(ranges(await submatchesOf('use --flag\n', '--flag')), [(4, 10)]);
      expect(ranges(await submatchesOf('- item\n', '- item')), [(0, 6)]);
      expect(ranges(await submatchesOf('a -b\n', '-[a-z]', useRegex: true)), [
        (2, 4),
      ]);
    });

    // Reddens when the case options are swapped, when Whole Word or the literal
    // reading of a query is dropped or always on, or when files other than
    // Markdown are searched.
    test('searchArguments turns each option into its flag', () {
      for (final matchCase in [false, true]) {
        for (final wholeWord in [false, true]) {
          for (final useRegex in [false, true]) {
            expect(
              RipgrepService.searchArguments(
                query: 'word',
                directoryPath: '/docs',
                matchCase: matchCase,
                wholeWord: wholeWord,
                useRegex: useRegex,
              ),
              [
                '--json',
                matchCase ? '-s' : '-i',
                if (wholeWord) '-w',
                if (!useRegex) '-F',
                ...['-g', '*.md', '-g', '*.markdown'],
                ...['--', 'word', '/docs'],
              ],
            );
          }
        }
      }
    });

    // Reddens when a file outside the allowed ones is read as a result.
    test('leaves out files that are not allowed', () async {
      const output =
          '{"type":"match","data":{"path":{"text":"/a.md"},'
          '"lines":{"text":"x\\n"},"line_number":1,"absolute_offset":0,'
          '"submatches":[{"match":{"text":"x"},"start":0,"end":1}]}}\n';
      expect(RipgrepService.readMatches(output, {'/b.md'}), isEmpty);
      expect(RipgrepService.readMatches(output, {'/a.md'}), hasLength(1));
    });
  });

  group('Global Search results', () {
    // Types a query into the view, which shows [results] for it.
    Future<void> pumpResults(
      WidgetTester tester,
      List<RipgrepMatch> results,
    ) async {
      late AppState appState;
      await tester.runAsync(() async {
        final root = Directory.systemTemp.createTempSync('siren_results_');
        addTearDown(() => root.deleteSync(recursive: true));
        SharedPreferences.setMockInitialValues({
          'explorer_root_path': root.path,
        });
        appState = await AppState.create();
      });
      await tester.pumpWidget(
        MaterialApp(
          theme: SirenTheme.light,
          home: ChangeNotifierProvider<AppState>.value(
            value: appState,
            child: Scaffold(
              body: GlobalSearchView(
                search: ({
                  required query,
                  required directoryPath,
                  required allowedFiles,
                  matchCase = false,
                  wholeWord = false,
                  useRegex = false,
                }) async => results,
              ),
            ),
          ),
        ),
      );
      await tester.enterText(find.byType(TextField), 'query');
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
    }

    // The runs of [line] drawn in the match style. Fails when no result draws
    // exactly [line].
    List<String> matchRuns(String line) {
      final paragraph = paragraphsIn(find.byType(GlobalSearchView))
          .singleWhere((paragraph) => paragraph.text.toPlainText() == line);
      final runs = <String>[];
      paragraph.text.visitChildren((span) {
        final style = span.style;
        if (span is TextSpan &&
            span.text != null &&
            style?.fontWeight == FontWeight.bold &&
            style?.backgroundColor != null) {
          runs.add(span.text!);
        }
        return true;
      });
      return runs;
    }

    // Reddens when offsets into the line are used on the trimmed text the
    // view draws, when only spaces and tabs count as the indent though the
    // trim also takes a full-width space, or when the reader hands over byte
    // offsets: the indent and the characters before a match each shift the
    // bold letters.
    testWidgets('draws the matched text of an indented line as the match', (
      WidgetTester tester,
    ) async {
      final results = await tester.runAsync(
        () => searchSource(
          'plain needle\n'
              '    indented needle, needle  \n'
              '\t- é日😀 needle here\r\n'
              '\u3000wide needle\n',
          'needle',
        ),
      );
      await pumpResults(tester, results!);
      expect(matchRuns('plain needle'), ['needle']);
      expect(matchRuns('indented needle, needle'), ['needle', 'needle']);
      expect(matchRuns('- é日😀 needle here'), ['needle']);
      expect(matchRuns('wide needle'), ['needle']);
    });

    // Reddens when a match that starts or ends in the trimmed white space
    // is dropped, shifted or throws, or when one wholly inside it draws a
    // match run.
    testWidgets('a match in the trimmed white space draws what is left of it', (
      WidgetTester tester,
    ) async {
      final results = await tester.runAsync(
        () async => [
          ...await searchSource('   lead word\n', '^ +lead', useRegex: true),
          ...await searchSource(
            '  word trail  \n',
            r'trail\s+',
            useRegex: true,
          ),
          ...await searchSource('  both sides  \n', r'^ +| +$', useRegex: true),
          ...await searchSource('    \n', ' '),
        ],
      );
      await pumpResults(tester, results!);
      expect(tester.takeException(), isNull);
      expect(matchRuns('lead word'), ['lead']);
      expect(matchRuns('word trail'), ['trail']);
      expect(matchRuns('both sides'), isEmpty);
      expect(matchRuns(''), isEmpty);
    });

    // Reddens when the open Find in File bar keeps its own text: the field
    // reads `alpha` over the matches of the tapped search, and a caret move in
    // it searches for `alpha` again. Also reddens when taking the query over
    // makes a regular expression literal, or leaves the field without a caret.
    testWidgets('a tapped result puts its query in the open find bar', (
      WidgetTester tester,
    ) async {
      final appState = await openSource(
        tester,
        'alpha one\n\nbeta two\n\nbeta three\n',
        rendered: false,
      );
      appState.showFindInFile();
      await tester.pumpWidget(
        MaterialApp(
          theme: SirenTheme.light,
          home: ChangeNotifierProvider<AppState>.value(
            value: appState,
            child: Scaffold(
              body: Column(
                children: [
                  const FindInFileBar(),
                  Expanded(
                    child: GlobalSearchView(
                      search:
                          ({
                            required query,
                            required directoryPath,
                            required allowedFiles,
                            matchCase = false,
                            wholeWord = false,
                            useRegex = false,
                          }) async => [
                            RipgrepMatch(
                              filePath: appState.currentFilePath!,
                              lineNumber: 5,
                              lineContent: 'beta three\n',
                              submatches: [
                                Submatch(text: 'beta', start: 0, end: 4),
                              ],
                            ),
                          ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      final findField = find.descendant(
        of: find.byType(FindInFileBar),
        matching: find.byType(TextField),
      );
      TextEditingController findText() =>
          tester.widget<TextField>(findField).controller!;
      await tester.enterText(findField, 'alpha');
      await tester.pumpAndSettle();
      expect(appState.findInFileMatchCount, 1);

      await tester.tap(find.text('.*'));
      await tester.enterText(
        find.descendant(
          of: find.byType(GlobalSearchView),
          matching: find.byType(TextField),
        ),
        'b.ta',
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 400));
      await tester.tap(find.textContaining('beta three', findRichText: true));
      await tester.pumpAndSettle();

      expect(findText().text, 'b.ta');
      expect(findText().selection, const TextSelection.collapsed(offset: 4));
      expect(appState.findInFileMatchCount, 2);
      expect(appState.findInFileActiveMatchIndex, 1);

      findText().selection = const TextSelection.collapsed(offset: 1);
      await tester.pumpAndSettle();
      expect(appState.findInFileQuery, 'b.ta');
      expect(appState.findInFileMatchCount, 2);
      expect(appState.findInFileActiveMatchIndex, 1);
    });
  });
}
