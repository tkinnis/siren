import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:file_selector/file_selector.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:markdown_engine_flutter/markdown_engine_flutter.dart'
    show
        MarkdownBuiltInRenderers,
        MarkdownController,
        MarkdownDocument,
        MarkdownTextMatch;
import 'package:path/path.dart' as path;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:watcher/watcher.dart';
import 'package:window_manager/window_manager.dart';

import 'siren_image_fetcher.dart';
import 'watcher_service.dart';
import 'file_indexer.dart';

class _PersistenceKeys {
  static const explorerRootPath = 'explorer_root_path';
  static const openFilePaths = 'open_file_paths';
  static const activeTabIndex = 'active_tab_index';
  static const fontSize = 'font_size';
  static const isRenderedView = 'is_rendered_view';
  static const sidebarWidth = 'sidebar_width';
  static const isExplorerVisible = 'is_explorer_visible';
  static const windowBounds = 'window_bounds';
  static const themeMode = 'theme_mode';
  static const includePatterns = 'include_patterns';
  static const excludePatterns = 'exclude_patterns';
  static const recentFiles = 'recent_files';
  static const recentDirectories = 'recent_directories';
  static const showFrontmatter = 'show_frontmatter';
}

class _Constants {
  static const Duration atomicSaveDelay = Duration(milliseconds: 200);
  static const Duration indexingDebounce = Duration(seconds: 2);
  static const int closedTabHistoryLimit = 20;
  static const int recentItemsLimit = 10;
}

class AppState extends ChangeNotifier {
  // Persistence
  final SharedPreferences _prefs;

  // Window State
  Rect? _windowBounds;
  Rect? get windowBounds => _windowBounds;

  // Theme State
  ThemeMode _themeMode = ThemeMode.system;
  ThemeMode get themeMode => _themeMode;

  // Tab Management
  final List<String> _openFilePaths = [];
  int _activeTabIndex = -1;
  final Map<String, String> _fileContents = {};
  final Map<String, double> _scrollOffsets = {};
  int _reloadRevision = 0;
  int get reloadRevision => _reloadRevision;

  late final WatcherService _watcherService;

  // File Explorer
  String? _explorerRootPath;
  List<String> _knownFiles = []; // Persistent index for Cmd+P
  List<String> _includePatterns = [];
  List<String> _excludePatterns = [];
  final List<String> _recentFiles = [];
  final List<String> _recentDirectories = [];

  // View Settings
  bool _isRenderedView = true;
  bool _showFrontmatter = true;
  double _fontSize = 14.0;
  bool _isLoading = false;

  // Sidebar State
  double _sidebarWidth = 250.0;
  bool _isExplorerVisible = true;

  // Find in File state
  bool _isFindInFileVisible = false;
  String _findInFileQuery = '';
  int _findInFileActiveMatchIndex = -1;
  List<(int, int)> _findInFileMatchRanges = const <(int, int)>[];
  bool _findInFileUseRegex = false;
  int? _pendingActiveMatchLine;

  // Find in File over the rendered view: the controller of each mounted
  // RenderedView keyed by its file (every visited tab stays mounted), the one
  // whose highlights are painted, what the matches were found in (the
  // document, the frontmatter visibility and the revision of the text find
  // searches), and the matches in the active file's view.
  final Map<String, ({MarkdownController target, VoidCallback listener})>
  _renderedFindTargets =
      <String, ({MarkdownController target, VoidCallback listener})>{};
  MarkdownController? _paintedRenderedFindTarget;
  ({MarkdownDocument document, bool showFrontmatter, int textRevision})?
  _renderedFindSource;
  List<MarkdownTextMatch> _renderedFindMatches = const <MarkdownTextMatch>[];

  // Sidebar navigation
  int _sidebarTabIndex = 0;

  // Pending scroll target
  ({int lineNumber, String text})? _pendingScrollTarget;

  // Focus & Navigation
  final FocusNode explorerFocusNode = FocusNode();
  Function(String path)? _onRevealInExplorer;

  // Navigation Events
  final StreamController<({int lineNumber, String text})>
  _navigationController = StreamController.broadcast();
  Stream<({int lineNumber, String text})> get navigationStream =>
      _navigationController.stream;

  final StreamController<String> _directoryChangeController =
      StreamController.broadcast();
  Stream<String> get directoryChangeStream => _directoryChangeController.stream;

  // History
  final List<String> _navigationHistory = [];
  final List<String> _closedTabs = [];
  int _historyIndex = -1;
  bool _isNavigatingHistory = false;

  Timer? _indexDebounceTimer;

  bool get canGoBack => _historyIndex > 0;
  bool get canGoForward =>
      _historyIndex >= 0 && _historyIndex < _navigationHistory.length - 1;

  // Getters
  List<String> get openFilePaths => List.unmodifiable(_openFilePaths);
  int get activeTabIndex => _activeTabIndex;
  String? get explorerRootPath => _explorerRootPath;
  List<String> get knownFiles => List.unmodifiable(_knownFiles);
  List<String> get includePatterns => List.unmodifiable(_includePatterns);
  List<String> get excludePatterns => List.unmodifiable(_excludePatterns);
  List<String> get recentFiles => List.unmodifiable(_recentFiles);
  List<String> get recentDirectories => List.unmodifiable(_recentDirectories);
  bool get isRenderedView => _isRenderedView;
  bool get showFrontmatter => _showFrontmatter;
  double get fontSize => _fontSize;
  bool get isLoading => _isLoading;
  double get sidebarWidth => _sidebarWidth;
  bool get isExplorerVisible => _isExplorerVisible;
  bool get isFindInFileVisible => _isFindInFileVisible;
  String get findInFileQuery => _findInFileQuery;
  int get findInFileActiveMatchIndex => _findInFileActiveMatchIndex;

  /// The `[start, end)` ranges of the Find in File matches in the raw source
  /// of the active file, in source order.
  List<(int, int)> get findInFileMatchRanges => _findInFileMatchRanges;

  /// The number of Find in File matches in the active view: in the rendered
  /// text of the document in the rendered view, and in the raw source in the
  /// raw view.
  int get findInFileMatchCount => _isRenderedView
      ? _renderedFindMatches.length
      : _findInFileMatchRanges.length;
  bool get findInFileUseRegex => _findInFileUseRegex;
  int get sidebarTabIndex => _sidebarTabIndex;
  ({int lineNumber, String text})? get pendingScrollTarget =>
      _pendingScrollTarget;

  String? get currentFilePath {
    if (_activeTabIndex >= 0 && _activeTabIndex < _openFilePaths.length) {
      return _openFilePaths[_activeTabIndex];
    }
    return null;
  }

  String get currentContent {
    final path = currentFilePath;
    if (path != null) {
      return getFileContent(path);
    }
    return '';
  }

  String getFileContent(String filePath) {
    final canonical = path.canonicalize(filePath);
    return _fileContents[canonical] ?? _fileContents[filePath] ?? '';
  }

  void setIncludePatterns(List<String> patterns) {
    _includePatterns = List.from(patterns);
    notifyListeners();
    _persistState();
    // Re-index with new patterns
    _debounceIndexing();
  }

  void setExcludePatterns(List<String> patterns) {
    _excludePatterns = List.from(patterns);
    notifyListeners();
    _persistState();
    _debounceIndexing();
  }

  void _debounceIndexing() {
    _indexDebounceTimer?.cancel();
    _indexDebounceTimer = Timer(_Constants.indexingDebounce, () {
      if (_explorerRootPath != null) {
        _startIndexing(_explorerRootPath!);
      }
    });
  }

  void _recordHistory(String filePath) {
    if (_isNavigatingHistory) return;
    final canonicalPath = path.canonicalize(filePath);

    // If we are not at the end of history, truncate forward history
    if (_historyIndex < _navigationHistory.length - 1) {
      _navigationHistory.removeRange(
        _historyIndex + 1,
        _navigationHistory.length,
      );
    }

    // Don't record duplicates if we are already at this path
    if (_navigationHistory.isNotEmpty &&
        path.canonicalize(_navigationHistory.last) == canonicalPath) {
      return;
    }

    _navigationHistory.add(canonicalPath);
    _historyIndex = _navigationHistory.length - 1;
    notifyListeners();
  }

  void _removeFromHistory(String canonicalPath) {
    if (_navigationHistory.isEmpty) {
      _historyIndex = -1;
      return;
    }

    final targetCanonical = path.canonicalize(canonicalPath);
    final String? currentHistoryPath =
        (_historyIndex >= 0 && _historyIndex < _navigationHistory.length)
        ? _navigationHistory[_historyIndex]
        : null;

    // Filter out all instances of targetCanonical
    final List<String> newHistory = [];
    for (final p in _navigationHistory) {
      if (path.canonicalize(p) != targetCanonical) {
        // Avoid adjacent duplicates when filtering
        if (newHistory.isEmpty ||
            path.canonicalize(newHistory.last) != path.canonicalize(p)) {
          newHistory.add(p);
        }
      }
    }

    _navigationHistory.clear();
    _navigationHistory.addAll(newHistory);

    if (_navigationHistory.isEmpty) {
      _historyIndex = -1;
    } else {
      // 1. If active file is in history, point to the latest occurrence of active file
      final activePath = currentFilePath;
      final activeCanonical = activePath != null
          ? path.canonicalize(activePath)
          : null;
      if (activeCanonical != null) {
        final activeIndex = _navigationHistory.lastIndexWhere(
          (p) => path.canonicalize(p) == activeCanonical,
        );
        if (activeIndex != -1) {
          _historyIndex = activeIndex;
          return;
        }
      }

      // 2. Otherwise, if currentHistoryPath was not removed and still in newHistory:
      if (currentHistoryPath != null &&
          path.canonicalize(currentHistoryPath) != targetCanonical) {
        final prevIndex = _navigationHistory.lastIndexWhere(
          (p) => path.canonicalize(p) == path.canonicalize(currentHistoryPath),
        );
        if (prevIndex != -1) {
          _historyIndex = prevIndex;
          return;
        }
      }

      // 3. Fallback: clamp _historyIndex to valid range
      _historyIndex = _historyIndex.clamp(0, _navigationHistory.length - 1);
    }
  }

  Future<void> goBack() async {
    if (!canGoBack) return;
    _historyIndex--;
    await _navigateToHistoryItem();
  }

  Future<void> goForward() async {
    if (!canGoForward) return;
    _historyIndex++;
    await _navigateToHistoryItem();
  }

  Future<void> _navigateToHistoryItem() async {
    if (_navigationHistory.isEmpty ||
        _historyIndex < 0 ||
        _historyIndex >= _navigationHistory.length) {
      return;
    }
    final historyPath = _navigationHistory[_historyIndex];
    final canonicalPath = path.canonicalize(historyPath);
    _isNavigatingHistory = true;

    // Check if file is already open
    final index = _openFilePaths.indexWhere(
      (p) => path.canonicalize(p) == canonicalPath,
    );
    if (index != -1) {
      setActiveTab(index);
    } else {
      // If file is no longer open, prune it from history and do not reopen
      _removeFromHistory(canonicalPath);
    }

    _isNavigatingHistory = false;
    notifyListeners();
  }

  static const MethodChannel _channel = MethodChannel(
    'com.tonykinnis.Siren/files',
  );

  /// Creates the app's state from the saved preferences.
  ///
  /// Network images come from [imageFetcher], or over HTTP when it is `null`.
  static Future<AppState> create({SirenImageFetcher? imageFetcher}) async {
    final prefs = await SharedPreferences.getInstance();
    final appState = AppState._internal(
      prefs,
      imageFetcher ?? HttpSirenImageFetcher(),
    );
    await appState._initialize();
    return appState;
  }

  /// Gets the network images of the open documents.
  final SirenImageFetcher imageFetcher;

  AppState._internal(this._prefs, this.imageFetcher) {
    _initChannel();
  }

  Future<void> _initialize() async {
    _watcherService = WatcherService(
      onFileEvent: (path, type) {
        if (type == ChangeType.REMOVE) {
          // Atomic save handling: wait and see
          Future.delayed(_Constants.atomicSaveDelay, () async {
            if (await File(path).exists()) {
              _stopWatching(path);
              _startWatching(path);
              _onFileModified(path);
            }
          });
        } else if (type == ChangeType.MODIFY) {
          _onFileModified(path);
        }
      },
      onDirectoryEvent: (path) {
        // AppState doesn't handle directory events directly currently,
        // but if we move directory watching here later, we can.
        // FileExplorer manages its own for now? No, we want centralized.
        // But FileExplorer is a widget. We can expose a Stream from AppState for directory changes.
        _directoryChangeController.add(path);

        // Re-index on directory changes (add/remove file/folder)
        // Debounce handled by caller? No, this is raw.
        // We should debounce re-indexing.
        _debounceIndexing();
      },
    );
    await _watcherService.init();

    // 1. Load Critical UI State (Fast, sync/prefs)
    _loadCriticalState();

    // 2. Load Non-Critical State (Background)
    // We don't await this to let the UI show up immediately
    _loadNonCriticalState();
  }

  void _loadCriticalState() {
    // Load explorer root (validate it still exists)
    final savedRoot = _prefs.getString(_PersistenceKeys.explorerRootPath);
    if (savedRoot != null &&
        savedRoot.isNotEmpty &&
        Directory(savedRoot).existsSync()) {
      _explorerRootPath = savedRoot;
    } else {
      try {
        _explorerRootPath = Directory.current.path;
      } catch (e) {
        final envVars = Platform.environment;
        _explorerRootPath = envVars['HOME'] ?? envVars['USERPROFILE'];
      }
    }

    if (_explorerRootPath != null) {
      _startIndexing(_explorerRootPath!);
    }

    _fontSize = _prefs.getDouble(_PersistenceKeys.fontSize) ?? 14.0;
    _isRenderedView = _prefs.getBool(_PersistenceKeys.isRenderedView) ?? true;
    _showFrontmatter = _prefs.getBool(_PersistenceKeys.showFrontmatter) ?? true;
    _sidebarWidth = _prefs.getDouble(_PersistenceKeys.sidebarWidth) ?? 250.0;
    _isExplorerVisible =
        _prefs.getBool(_PersistenceKeys.isExplorerVisible) ?? true;

    _includePatterns =
        _prefs.getStringList(_PersistenceKeys.includePatterns) ?? [];
    _excludePatterns =
        _prefs.getStringList(_PersistenceKeys.excludePatterns) ?? [];

    final savedRecentFiles =
        _prefs.getStringList(_PersistenceKeys.recentFiles) ?? [];
    _recentFiles
      ..clear()
      ..addAll(savedRecentFiles);

    final savedRecentDirs =
        _prefs.getStringList(_PersistenceKeys.recentDirectories) ?? [];
    _recentDirectories
      ..clear()
      ..addAll(savedRecentDirs);
    if (_explorerRootPath != null) {
      _addRecentDirectory(_explorerRootPath!);
    }

    final themeIndex = _prefs.getInt(_PersistenceKeys.themeMode);
    if (themeIndex != null &&
        themeIndex >= 0 &&
        themeIndex < ThemeMode.values.length) {
      _themeMode = ThemeMode.values[themeIndex];
    }

    final boundsList = _prefs.getStringList(_PersistenceKeys.windowBounds);
    if (boundsList != null && boundsList.length == 4) {
      try {
        _windowBounds = Rect.fromLTWH(
          double.parse(boundsList[0]),
          double.parse(boundsList[1]),
          double.parse(boundsList[2]),
          double.parse(boundsList[3]),
        );
      } catch (e) {
        debugPrint('Error loading window bounds: $e');
      }
    }
  }

  Future<void> _startIndexing(String rootPath) async {
    try {
      // Must pass copies of lists because isolate can't access closure variables directly
      final includes = List<String>.from(_includePatterns);
      final excludes = List<String>.from(_excludePatterns);

      final files = await _runFileIndexerScanInIsolate(
        rootPath,
        includes,
        excludes,
      );
      _knownFiles = files;
      // Sort for consistent display
      _knownFiles.sort(
        (a, b) => path
            .basename(a)
            .toLowerCase()
            .compareTo(path.basename(b).toLowerCase()),
      );
      notifyListeners(); // Notify search modal if open
    } catch (e) {
      debugPrint('Error indexing files: $e');
    }
  }

  Future<void> _loadNonCriticalState() async {
    final savedPaths =
        _prefs.getStringList(_PersistenceKeys.openFilePaths) ?? [];
    final savedActiveIndex =
        _prefs.getInt(_PersistenceKeys.activeTabIndex) ?? -1;

    if (savedPaths.isEmpty) {
      notifyListeners();
      try {
        await _channel.invokeMethod('flutterReady');
      } catch (_) {}
      return;
    }

    final hadExternallyOpenedFile =
        _openFilePaths.isNotEmpty && _activeTabIndex >= 0;
    final currentActivePath = currentFilePath;

    try {
      // Run file loading and decoding in a separate isolate.
      // Isolate.run uses Isolate.exit() internally to transfer the result
      // to the main thread without copying (zero-copy), eliminating UI jank.
      final loadedFiles = await _runReadFilesFromDiskInIsolate(savedPaths);

      // Apply results to state on main thread
      for (final filePath in savedPaths) {
        if (loadedFiles.containsKey(filePath)) {
          final canonical = path.canonicalize(filePath);
          final alreadyOpen = _openFilePaths.any(
            (p) => path.canonicalize(p) == canonical,
          );
          if (!alreadyOpen) {
            _fileContents[filePath] = loadedFiles[filePath]!;
            _openFilePaths.add(filePath);
          }
        }
      }

      // Update UI immediately so user sees content
      notifyListeners();

      // Setup watchers in the background, staggering them to avoid UI jank
      for (final filePath in savedPaths) {
        if (loadedFiles.containsKey(filePath)) {
          // Yield to the event loop before each watcher setup
          await Future.delayed(Duration.zero);
          _startWatching(filePath);
        }
      }
    } catch (e) {
      debugPrint('Error loading files in background: $e');
    }

    // Restore active tab unless an external file was already opened on launch
    if (hadExternallyOpenedFile && currentActivePath != null) {
      final idx = _openFilePaths.indexWhere(
        (p) => path.canonicalize(p) == path.canonicalize(currentActivePath),
      );
      if (idx != -1) {
        _activeTabIndex = idx;
      }
    } else if (savedActiveIndex >= 0 &&
        savedActiveIndex < _openFilePaths.length) {
      _activeTabIndex = savedActiveIndex;
    } else if (_openFilePaths.isNotEmpty) {
      _activeTabIndex = 0;
    }

    // Ensure active tab is watched if not already and recorded in history
    if (_activeTabIndex >= 0 && _activeTabIndex < _openFilePaths.length) {
      final activeFile = _openFilePaths[_activeTabIndex];
      _startWatching(activeFile);
      _recordHistory(activeFile);
    }

    notifyListeners();
    try {
      await _channel.invokeMethod('flutterReady');
    } catch (_) {}
  }

  /// Static method to run in the isolate. Reads multiple files in parallel.
  static Future<Map<String, String>> _readFilesFromDisk(
    List<String> paths,
  ) async {
    final Map<String, String> results = {};
    await Future.wait(
      paths.map((path) async {
        try {
          final file = File(path);
          if (await file.exists()) {
            results[path] = await file.readAsString();
          }
        } catch (e) {
          // Ignore individual file errors in the isolate
        }
      }),
    );
    return results;
  }

  static Future<List<String>> _runFileIndexerScanInIsolate(
    String rootPath,
    List<String> includes,
    List<String> excludes,
  ) {
    return Isolate.run(
      () => FileIndexer.scan(
        rootPath,
        includePatterns: includes,
        excludePatterns: excludes,
      ),
    );
  }

  static Future<Map<String, String>> _runReadFilesFromDiskInIsolate(
    List<String> savedPaths,
  ) {
    return Isolate.run(() => _readFilesFromDisk(savedPaths));
  }

  Future<void> _persistState() async {
    await _prefs.setString(
      _PersistenceKeys.explorerRootPath,
      _explorerRootPath ?? '',
    );
    await _prefs.setStringList(_PersistenceKeys.openFilePaths, _openFilePaths);
    await _prefs.setInt(_PersistenceKeys.activeTabIndex, _activeTabIndex);
    await _prefs.setDouble(_PersistenceKeys.fontSize, _fontSize);
    await _prefs.setBool(_PersistenceKeys.isRenderedView, _isRenderedView);
    await _prefs.setBool(_PersistenceKeys.showFrontmatter, _showFrontmatter);
    await _prefs.setDouble(_PersistenceKeys.sidebarWidth, _sidebarWidth);
    await _prefs.setBool(
      _PersistenceKeys.isExplorerVisible,
      _isExplorerVisible,
    );
    await _prefs.setStringList(
      _PersistenceKeys.includePatterns,
      _includePatterns,
    );
    await _prefs.setStringList(
      _PersistenceKeys.excludePatterns,
      _excludePatterns,
    );
    await _prefs.setStringList(_PersistenceKeys.recentFiles, _recentFiles);
    await _prefs.setStringList(
      _PersistenceKeys.recentDirectories,
      _recentDirectories,
    );
  }

  void _addRecentFile(String filePath) {
    final canonical = path.canonicalize(filePath);
    _recentFiles.removeWhere((p) => path.canonicalize(p) == canonical);
    _recentFiles.insert(0, canonical);
    if (_recentFiles.length > _Constants.recentItemsLimit) {
      _recentFiles.removeRange(
        _Constants.recentItemsLimit,
        _recentFiles.length,
      );
    }
  }

  void _addRecentDirectory(String dirPath) {
    final canonical = path.canonicalize(dirPath);
    _recentDirectories.removeWhere((p) => path.canonicalize(p) == canonical);
    _recentDirectories.insert(0, canonical);
    if (_recentDirectories.length > _Constants.recentItemsLimit) {
      _recentDirectories.removeRange(
        _Constants.recentItemsLimit,
        _recentDirectories.length,
      );
    }
  }

  void clearRecentItems() {
    _recentFiles.clear();
    _recentDirectories.clear();
    notifyListeners();
    _persistState();
  }

  void setWindowBounds(Rect bounds) {
    _windowBounds = bounds;
    _prefs.setStringList(_PersistenceKeys.windowBounds, [
      bounds.left.toString(),
      bounds.top.toString(),
      bounds.width.toString(),
      bounds.height.toString(),
    ]);
  }

  void setThemeMode(ThemeMode mode) {
    _themeMode = mode;
    _prefs.setInt(_PersistenceKeys.themeMode, mode.index);
    notifyListeners();
  }

  void setShowFrontmatter(bool show) {
    if (_showFrontmatter != show) {
      _showFrontmatter = show;
      _prefs.setBool(_PersistenceKeys.showFrontmatter, show);
      notifyListeners();
    }
  }

  void setExplorerRevealCallback(Function(String path)? callback) {
    _onRevealInExplorer = callback;
  }

  void _revealInExplorer(String path) {
    _onRevealInExplorer?.call(path);
  }

  void _startWatching(String path) {
    _watcherService.watchFile(path);
  }

  void _stopWatching(String path) {
    _watcherService.unwatchFile(path);
  }

  void watchDirectory(String path) {
    _watcherService.watchDirectory(path);
  }

  void unwatchDirectory(String path) {
    _watcherService.unwatchDirectory(path);
  }

  Future<void> _onFileModified(String path, {bool forceNotify = false}) async {
    try {
      final file = File(path);
      if (await file.exists()) {
        // Read raw content
        final content = await file.readAsString();

        // Only notify if content actually changed or forced reload
        if (forceNotify || _fileContents[path] != content) {
          _fileContents[path] = content;
          if (path == currentFilePath) {
            _recomputeFindMatches(resetActive: false);
          }
          notifyListeners();
        }
      }
    } on FileSystemException {
      // File was deleted or moved during file watcher event
    } catch (e) {
      debugPrint('Error reloading modified file $path: $e');
    }
  }

  Future<void> reloadCurrentFile() async {
    final activePath = currentFilePath;
    if (activePath != null) {
      try {
        PaintingBinding.instance.imageCache.clear();
        PaintingBinding.instance.imageCache.clearLiveImages();
      } catch (_) {}
      MarkdownBuiltInRenderers.clearCaches();
      imageFetcher.clear();
      _startWatching(activePath);
      _reloadRevision++;
      await _onFileModified(activePath, forceNotify: true);
    }
  }

  void _initChannel() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'openFile') {
        final String targetPath = call.arguments as String;
        if (Directory(targetPath).existsSync()) {
          await setExplorerRootPath(targetPath);
        } else {
          await openFileAndSetDirectory(targetPath);
        }
        try {
          final window = WindowManager.instance.getCurrent();
          if (window != null) {
            if (window.isMinimized) {
              window.restore();
            }
            window.show();
            window.focus();
          }
        } on ArgumentError {
          // Native window library is unavailable in headless test environments.
        }
      }
    });
  }

  Future<void> setExplorerRootPath(String directoryPath) async {
    final canonicalDir = path.canonicalize(directoryPath);
    if (!Directory(canonicalDir).existsSync()) return;
    _explorerRootPath = canonicalDir;
    _addRecentDirectory(canonicalDir);
    _startIndexing(canonicalDir);
    notifyListeners();
    await _persistState();
  }

  Future<void> openDirectory() async {
    try {
      final String? directoryPath = await getDirectoryPath();
      if (directoryPath != null) {
        await setExplorerRootPath(directoryPath);
      }
    } catch (e) {
      debugPrint('Error opening directory: $e');
    }
  }

  Future<void> openFileAndSetDirectory(String filePath) async {
    await openFile(filePath);
    await setExplorerRootPath(path.dirname(filePath));
  }

  Future<void> openFile(String filePath, {bool inNewTab = true}) async {
    final canonicalPath = path.canonicalize(filePath);

    // If already open, switch to it without duplicating
    final existingIndex = _openFilePaths.indexWhere(
      (p) => path.canonicalize(p) == canonicalPath,
    );
    if (existingIndex != -1) {
      _addRecentFile(canonicalPath);
      setActiveTab(existingIndex);
      _revealInExplorer(canonicalPath);
      return;
    }

    _isLoading = true;
    notifyListeners();

    try {
      final file = File(canonicalPath);
      if (await file.exists()) {
        final content = await file.readAsString();

        _fileContents[canonicalPath] = content;
        _addRecentFile(canonicalPath);

        // Stop watching previous active file
        if (_activeTabIndex >= 0 && _activeTabIndex < _openFilePaths.length) {
          _stopWatching(_openFilePaths[_activeTabIndex]);
        }

        if (!inNewTab &&
            _activeTabIndex >= 0 &&
            _activeTabIndex < _openFilePaths.length) {
          // Replace current tab in-place
          final oldPath = _openFilePaths[_activeTabIndex];
          _openFilePaths[_activeTabIndex] = canonicalPath;
          if (oldPath != canonicalPath) {
            _fileContents.remove(oldPath);
            _scrollOffsets.remove(oldPath);
            _stopWatching(oldPath);
            _removeFromHistory(oldPath);
          }
        } else {
          // Open in a new tab
          _openFilePaths.add(canonicalPath);
          _activeTabIndex = _openFilePaths.length - 1;
        }

        _revealInExplorer(canonicalPath);

        if (_isFindInFileVisible && _findInFileQuery.isNotEmpty) {
          _recomputeFindMatches(resetActive: true);
          final pendingLine = _pendingActiveMatchLine;
          _pendingActiveMatchLine = null;
          if (pendingLine != null && !_isRenderedView) {
            for (int i = 0; i < _findInFileMatchRanges.length; i++) {
              final offset = _findInFileMatchRanges[i].$1;
              if (getLineNumberForOffset(content, offset) == pendingLine) {
                _findInFileActiveMatchIndex = i;
                break;
              }
            }
          }
          if (findInFileMatchCount > 0) {
            Future.microtask(() => _scrollToActiveMatch());
          }
        }

        // Start watching the new file
        _startWatching(canonicalPath);

        _recordHistory(canonicalPath);
        _persistState();
      }
    } catch (e) {
      debugPrint('Error reading file: $e');
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  void closeFile(String filePath) {
    final canonicalPath = path.canonicalize(filePath);
    final index = _openFilePaths.indexWhere(
      (p) => path.canonicalize(p) == canonicalPath,
    );
    if (index == -1) return;

    final previousActivePath = currentFilePath;
    final targetPath = _openFilePaths[index];
    _closedTabs.add(targetPath);
    if (_closedTabs.length > _Constants.closedTabHistoryLimit) {
      _closedTabs.removeAt(0);
    }

    _openFilePaths.removeAt(index);
    _fileContents.remove(targetPath);
    _scrollOffsets.remove(targetPath);
    _stopWatching(targetPath);

    if (_openFilePaths.isEmpty) {
      _activeTabIndex = -1;
    } else {
      // If we closed the active tab, or a tab before it, adjust index
      if (_activeTabIndex >= index) {
        _activeTabIndex = (_activeTabIndex - 1).clamp(
          0,
          _openFilePaths.length - 1,
        );
      }
      // Start watching the new active tab
      if (_activeTabIndex >= 0) {
        final newActivePath = _openFilePaths[_activeTabIndex];
        _startWatching(newActivePath);
        _onFileModified(newActivePath); // Refresh content
      }
    }
    if (currentFilePath != previousActivePath) {
      _findFollowsActiveFile();
    }

    _removeFromHistory(canonicalPath);

    notifyListeners();
    _persistState();
  }

  void closeAllFiles() {
    if (_openFilePaths.isEmpty) return;

    // Add all to closed history
    for (final path in _openFilePaths) {
      _closedTabs.add(path);
    }
    // Trim history
    if (_closedTabs.length > _Constants.closedTabHistoryLimit) {
      _closedTabs.removeRange(
        0,
        _closedTabs.length - _Constants.closedTabHistoryLimit,
      );
    }

    // Cleanup watchers
    for (final path in _openFilePaths) {
      _stopWatching(path);
      _fileContents.remove(path);
      _scrollOffsets.remove(path);
    }

    _openFilePaths.clear();
    _activeTabIndex = -1;
    _findFollowsActiveFile();
    _navigationHistory.clear();
    _historyIndex = -1;
    notifyListeners();
    _persistState();
  }

  void closeOtherFilesFor(String targetPath) {
    final canonicalTarget = path.canonicalize(targetPath);
    final toClose = _openFilePaths
        .where((p) => path.canonicalize(p) != canonicalTarget)
        .toList();
    for (final p in toClose) {
      closeFile(p);
    }
  }

  void closeOtherFiles() {
    final activePath = currentFilePath;
    if (activePath == null) return;
    closeOtherFilesFor(activePath);
  }

  void reopenClosedTab() {
    if (_closedTabs.isEmpty) return;
    final path = _closedTabs.removeLast();
    openFile(path);
  }

  void closeCurrentFile() {
    final path = currentFilePath;
    if (path != null) {
      closeFile(path);
    }
  }

  void setActiveTab(int index) {
    if (index >= 0 && index < _openFilePaths.length) {
      // Stop watching old tab (if any)
      if (_activeTabIndex >= 0 && _activeTabIndex < _openFilePaths.length) {
        _stopWatching(_openFilePaths[_activeTabIndex]);
      }

      _activeTabIndex = index;
      final newPath = _openFilePaths[index];

      _findFollowsActiveFile();

      _recordHistory(newPath);

      notifyListeners();
      _revealInExplorer(newPath);
      _persistState();

      // Defer watcher setup and content refresh to ensure instant UI response
      Future.microtask(() {
        if (_activeTabIndex == index) {
          // Start watching new tab
          _startWatching(newPath);
          // Refresh content in case it changed while backgrounded
          _onFileModified(newPath);
        }
      });
    }
  }

  void reorderTabsDirect(int oldIndex, int newIndex) {
    if (oldIndex < 0 ||
        oldIndex >= _openFilePaths.length ||
        newIndex < 0 ||
        newIndex >= _openFilePaths.length) {
      return;
    }
    final String item = _openFilePaths.removeAt(oldIndex);
    _openFilePaths.insert(newIndex, item);

    // Update active tab index to follow the moved item
    if (_activeTabIndex == oldIndex) {
      _activeTabIndex = newIndex;
    } else if (_activeTabIndex > oldIndex && _activeTabIndex <= newIndex) {
      _activeTabIndex--;
    } else if (_activeTabIndex < oldIndex && _activeTabIndex >= newIndex) {
      _activeTabIndex++;
    }

    notifyListeners();
    _persistState();
  }

  void reorderTabs(int oldIndex, int newIndex) {
    if (oldIndex < newIndex) {
      newIndex -= 1;
    }
    reorderTabsDirect(oldIndex, newIndex);
  }

  void toggleViewMode() {
    setRenderedView(!_isRenderedView);
  }

  void setRenderedView(bool isRendered) {
    if (_isRenderedView != isRendered) {
      _isRenderedView = isRendered;
      // The other view's matches are counted and painted from here on.
      _recomputeFindMatches(resetActive: true);
      notifyListeners();
      _persistState();
    }
  }

  void clearPendingScrollTarget() {
    _pendingScrollTarget = null;
  }

  void increaseFontSize() {
    _fontSize = (_fontSize + 2).clamp(8.0, 48.0);
    notifyListeners();
    _persistState();
  }

  void decreaseFontSize() {
    _fontSize = (_fontSize - 2).clamp(8.0, 48.0);
    notifyListeners();
    _persistState();
  }

  void resetFontSize() {
    _fontSize = 14.0;
    notifyListeners();
    _persistState();
  }

  void setSidebarWidth(double width) {
    _sidebarWidth = width.clamp(150.0, 500.0);
    notifyListeners();
  }

  void saveSidebarWidth() {
    _persistState();
  }

  void toggleExplorerVisibility() {
    _isExplorerVisible = !_isExplorerVisible;
    notifyListeners();
    _persistState();
  }

  void setContent(String content) {
    final path = currentFilePath;
    if (path != null) {
      _fileContents[path] = content;
      notifyListeners();
    }
  }

  double getScrollOffset(String filePath) {
    final canonical = path.canonicalize(filePath);
    return _scrollOffsets[canonical] ?? _scrollOffsets[filePath] ?? 0.0;
  }

  void setScrollOffset(String filePath, double offset) {
    _scrollOffsets[path.canonicalize(filePath)] = offset;
  }

  /// Asks the active view to show the source line [lineNumber], counted from
  /// one.
  ///
  /// The rendered view goes to the heading whose anchor or text is [text] when
  /// there is one, else to the block that holds the line; the raw view goes to
  /// the line.
  void scrollTo(int lineNumber, String text) {
    final target = (lineNumber: lineNumber, text: text);
    _pendingScrollTarget = target;
    _navigationController.add(target);
  }

  void setSidebarTabIndex(int index) {
    if (_sidebarTabIndex != index) {
      _sidebarTabIndex = index;
      notifyListeners();
    }
  }

  /// Shows the Find in File bar over the active view, rendered or raw.
  void showFindInFile() {
    _isFindInFileVisible = true;
    notifyListeners();
  }

  void hideFindInFile() {
    _isFindInFileVisible = false;
    _findInFileQuery = '';
    _recomputeFindMatches(resetActive: true);
    notifyListeners();
  }

  void setFindInFileQuery(String query, {bool useRegex = false}) {
    _findInFileQuery = query;
    _findInFileUseRegex = useRegex;
    _recomputeFindMatches(resetActive: true);
    if (findInFileMatchCount > 0) {
      _scrollToActiveMatch();
    }
    notifyListeners();
  }

  /// Makes [target] the Find in File target of the rendered view of
  /// [filePath], replacing an earlier view's target for the same file.
  ///
  /// Find in File in the rendered view searches, paints and reveals through
  /// the target of the active file only, so a tab switch moves it to that
  /// tab's view. The engine leaves out of the search what the view draws as a
  /// picture (a formula, a diagram, an image's alternative text), so every
  /// match can be painted. Matches are found again whenever the active
  /// target's document, frontmatter visibility or searched text changes.
  /// Notifies nothing, so a view may call it while building.
  void attachRenderedFindTarget(String filePath, MarkdownController target) {
    final key = path.canonicalize(filePath);
    final existing = _renderedFindTargets[key];
    if (existing != null) {
      if (identical(existing.target, target)) return;
      _stopListening(existing);
    }
    void listener() {
      if (identical(_renderedFindTarget, target)) {
        _onRenderedFindTargetChanged();
      }
    }

    _renderedFindTargets[key] = (target: target, listener: listener);
    target.addListener(listener);
    target.findTextRevision.addListener(listener);
    if (identical(_renderedFindTarget, target)) {
      _forgetRenderedFindMatches();
    }
  }

  /// Stops using [target] for Find in File, when the view of [filePath]
  /// unmounts.
  ///
  /// Notifies nothing, so a view may call it while it is disposed.
  void detachRenderedFindTarget(String filePath, MarkdownController target) {
    if (identical(_paintedRenderedFindTarget, target)) {
      _paintedRenderedFindTarget = null;
    }
    final key = path.canonicalize(filePath);
    final existing = _renderedFindTargets[key];
    if (existing == null || !identical(existing.target, target)) return;
    final wasActive = identical(_renderedFindTarget, target);
    _stopListening(existing);
    _renderedFindTargets.remove(key);
    if (wasActive) {
      _forgetRenderedFindMatches();
    }
  }

  static void _stopListening(
    ({MarkdownController target, VoidCallback listener}) attached,
  ) {
    attached.target.removeListener(attached.listener);
    attached.target.findTextRevision.removeListener(attached.listener);
  }

  /// The Find in File target of the active file's rendered view, or `null`
  /// while that view is not mounted.
  MarkdownController? get _renderedFindTarget {
    final filePath = currentFilePath;
    if (filePath == null || _renderedFindTargets.isEmpty) return null;
    return _renderedFindTargets[path.canonicalize(filePath)]?.target;
  }

  /// Drops the rendered matches, so the next document the active target
  /// publishes finds them again.
  void _forgetRenderedFindMatches() {
    _renderedFindSource = null;
    _renderedFindMatches = const <MarkdownTextMatch>[];
  }

  /// Finds, paints and reveals against the file that just became active (or
  /// against none), clearing the highlights of the view it replaces.
  void _findFollowsActiveFile() {
    _recomputeFindMatches(resetActive: true);
    if (_isFindInFileVisible && findInFileMatchCount > 0) {
      Future.microtask(() => _scrollToActiveMatch());
    }
  }

  /// What [MarkdownController.find] on [target] searches.
  static ({MarkdownDocument document, bool showFrontmatter, int textRevision})
  _findSourceOf(MarkdownController target) => (
    document: target.document,
    showFrontmatter: target.showFrontmatter,
    textRevision: target.findTextRevision.value,
  );

  void _onRenderedFindTargetChanged() {
    final target = _renderedFindTarget;
    if (target == null) return;
    final source = _findSourceOf(target);
    final searched = _renderedFindSource;
    if (searched != null &&
        identical(source.document, searched.document) &&
        source.showFrontmatter == searched.showFrontmatter &&
        source.textRevision == searched.textRevision) {
      return;
    }
    if (_findInFileQuery.isEmpty) {
      _renderedFindSource = source;
      return;
    }
    final hadActiveMatch = _findInFileActiveMatchIndex >= 0;
    _recomputeFindMatches(resetActive: false);
    if (!hadActiveMatch && _isRenderedView && findInFileMatchCount > 0) {
      _scrollToActiveMatch();
    }
    notifyListeners();
  }

  /// Finds the query again in the raw source and, through the active file's
  /// rendered view target, in the rendered text, then picks the active match:
  /// the first one when [resetActive] is `true` or none was active, else the
  /// same index clamped to the new count. Paints the rendered view's
  /// highlights.
  void _recomputeFindMatches({required bool resetActive}) {
    final target = _renderedFindTarget;
    if (_findInFileQuery.isEmpty) {
      _findInFileMatchRanges = const <(int, int)>[];
      _renderedFindMatches = const <MarkdownTextMatch>[];
    } else {
      _findInFileMatchRanges = findMatchRanges(
        currentContent,
        _findInFileQuery,
        useRegex: _findInFileUseRegex,
      );
      _renderedFindMatches = target == null
          ? const <MarkdownTextMatch>[]
          : target.find(
              findInFilePattern(
                _findInFileQuery,
                useRegex: _findInFileUseRegex,
              ),
            );
    }
    _renderedFindSource = target == null ? null : _findSourceOf(target);

    final count = findInFileMatchCount;
    if (count == 0) {
      _findInFileActiveMatchIndex = -1;
    } else if (resetActive || _findInFileActiveMatchIndex < 0) {
      _findInFileActiveMatchIndex = 0;
    } else {
      _findInFileActiveMatchIndex = _findInFileActiveMatchIndex.clamp(
        0,
        count - 1,
      );
    }
    _paintRenderedHighlights();
  }

  /// Paints the rendered matches on the active file's view, the active one in
  /// the current-match colour, or clears them outside the rendered view.
  /// Clears the view painted before when the active file's view is another.
  void _paintRenderedHighlights() {
    final target = _renderedFindTarget;
    final painted = _paintedRenderedFindTarget;
    if (painted != null && !identical(painted, target)) {
      painted.clearHighlights();
      _paintedRenderedFindTarget = null;
    }
    if (target == null) return;
    if (!_isRenderedView || _renderedFindMatches.isEmpty) {
      target.clearHighlights();
      _paintedRenderedFindTarget = null;
      return;
    }
    target.setHighlights(
      _renderedFindMatches,
      current: _renderedFindMatches.elementAtOrNull(
        _findInFileActiveMatchIndex,
      ),
    );
    _paintedRenderedFindTarget = target;
  }

  void setActiveMatchIndexToLine(int lineNumber) {
    if (_isLoading) {
      _pendingActiveMatchLine = lineNumber;
      return;
    }

    if (_findInFileMatchRanges.isEmpty) return;
    for (int i = 0; i < _findInFileMatchRanges.length; i++) {
      final offset = _findInFileMatchRanges[i].$1;
      final line = getLineNumberForOffset(currentContent, offset);
      if (line == lineNumber) {
        _findInFileActiveMatchIndex = i;
        notifyListeners();
        break;
      }
    }
  }

  void nextFindMatch() {
    final count = findInFileMatchCount;
    if (count == 0) return;
    _findInFileActiveMatchIndex = (_findInFileActiveMatchIndex + 1) % count;
    _scrollToActiveMatch();
    notifyListeners();
  }

  void prevFindMatch() {
    final count = findInFileMatchCount;
    if (count == 0) return;
    _findInFileActiveMatchIndex =
        (_findInFileActiveMatchIndex - 1 + count) % count;
    _scrollToActiveMatch();
    notifyListeners();
  }

  /// Brings the active match into view: the rendered view repaints the
  /// current match and reveals it (opening a closed `<details>` and scrolling
  /// to a block that is not built yet), the raw view scrolls to its line.
  void _scrollToActiveMatch() {
    final index = _findInFileActiveMatchIndex;
    if (_isRenderedView) {
      final target = _renderedFindTarget;
      if (target == null || index < 0 || index >= _renderedFindMatches.length) {
        return;
      }
      _paintRenderedHighlights();
      unawaited(target.revealMatch(_renderedFindMatches[index]));
      return;
    }
    if (index < 0 || index >= _findInFileMatchRanges.length) {
      return;
    }
    final offset = _findInFileMatchRanges[index].$1;
    final lineNumber = getLineNumberForOffset(currentContent, offset);
    scrollTo(lineNumber, '');
  }

  /// The pattern Find in File matches with, in both views: [query] ignoring
  /// case, as a regular expression when [useRegex] is `true` and the query is
  /// a valid one, else literally.
  static Pattern findInFilePattern(String query, {bool useRegex = false}) {
    if (useRegex) {
      try {
        return RegExp(query, caseSensitive: false);
      } on FormatException {
        // An invalid expression matches literally.
      }
    }
    return RegExp(RegExp.escape(query), caseSensitive: false);
  }

  /// The `[start, end)` ranges of the non-empty matches of [query] in
  /// [text], matched with [findInFilePattern].
  List<(int, int)> findMatchRanges(
    String text,
    String query, {
    bool useRegex = false,
  }) {
    if (query.isEmpty) return const <(int, int)>[];
    return findInFilePattern(query, useRegex: useRegex)
        .allMatches(text)
        .where((m) => m.end > m.start)
        .map((m) => (m.start, m.end))
        .toList();
  }

  /// The start offsets of [findMatchRanges].
  List<int> findMatchOffsets(
    String text,
    String query, {
    bool useRegex = false,
  }) => <int>[
    for (final range in findMatchRanges(text, query, useRegex: useRegex))
      range.$1,
  ];

  int getLineNumberForOffset(String content, int offset) {
    if (offset <= 0) return 1;
    int lines = 1;
    for (int i = 0; i < offset && i < content.length; i++) {
      if (content.codeUnitAt(i) == 10) {
        // '\n'
        lines++;
      }
    }
    return lines;
  }

  @override
  void dispose() {
    _indexDebounceTimer?.cancel();
    _navigationController.close();
    _directoryChangeController.close();
    _watcherService.dispose();
    explorerFocusNode.dispose();
    super.dispose();
  }
}
