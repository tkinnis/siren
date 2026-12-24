---
title: Siren Architecture & Development
category: Engineering Guide
tags: [architecture, flutter, isolates, ripgrep, mermaid]
---

# Siren Architecture & Development

This document describes the architectural design and implementation patterns used in **Siren**.

---

## 1. High-Level Architecture

Siren is built using Flutter for macOS desktop. It employs a reactive unidirectional data flow centered around `AppState`, combined with `markdown_engine_flutter` virtualized sliver rendering and background Dart isolates to ensure the main UI thread remains responsive at 120 FPS.

```mermaid
graph TD
    UI[Flutter UI Widgets] -->|Action Dispatch| State[AppState ChangeNotifier]
    State -->|State Updates| UI
    UI -->|Virtualized AST & Slivers| MdEngine[markdown_engine_flutter]
    MdEngine -->|Off-Thread LaTeX & Mermaid| BuiltInIsolates[MarkdownBuiltInRenderers Worker Pool]
    State -->|Background Scan| IndexerIsolate[File Indexer Isolate]
    State -->|Search Process| Ripgrep[Ripgrep Subprocess]
    State -->|File Events| Watcher[WatcherService]
```

---

## 2. Core Subsystems

### State Management (`lib/app_state.dart`)
- Centralized `AppState` extending `ChangeNotifier`.
- Manages open tabs, active document content, navigation history stacks, font sizes, themes, and search states.
- Persists critical UI state (recent files, sidebar visibility, theme, window bounds) to `SharedPreferences` and clears built-in renderer caches via `MarkdownBuiltInRenderers.clearCaches()`.

### Background Isolates & Processes
- **File Indexer (`lib/file_indexer.dart`)**: Traverses the workspace filesystem recursively inside a separate Dart isolate, filtering via include/exclude patterns and building an index of known Markdown documents.
- **Built-In Document & Mermaid Isolates (`markdown_engine_flutter`)**: Offloads large-document parsing (`MarkdownDocumentReader`) and vector Mermaid compilation (`MarkdownBuiltInRenderers.warmUp()` persistent worker pool using zero-copy `TransferableTypedData`) off the UI isolate cleanly.
- **Ripgrep Service (`lib/ripgrep_service.dart`)**: Spawns a background `rg` process with JSON output parsing for high-throughput global workspace searches. `RipgrepService.readMatches` reads that output and is the one place that turns ripgrep's UTF-8 byte offsets into offsets into the line's string.

### Search Services
- **Fuzzy Matcher (`lib/fuzzy_matcher.dart`)**: Multi-token fuzzy matching with word-boundary and camelCase prioritization.
- **Ripgrep Service (`lib/ripgrep_service.dart`)**: High-throughput global workspace search with clickable file and line jumps in both Raw and Rendered views (`MarkdownController.scrollToLine`).

### Live File Watching (`lib/watcher_service.dart`)
- Monitors file system modification and removal events.
- Employs debounce timers and delay strategies to handle macOS atomic saves (where editors write to a temporary file, delete the original, and rename).

### Virtualized Markdown, LaTeX, Mermaid & SVG Rendering (`markdown_engine_flutter`, `lib/rendered_view.dart`, `lib/code_highlight.dart`, `lib/siren_image_builder.dart`)
- `RenderedView` delegates parsing, sliver virtualization, GFM HTML conversion, GitHub alerts, YAML frontmatter cards, footnotes with inline `↩︎` back-links, OpenType `MATH` LaTeX (`tex_math_flutter` with `NewCMMath-Regular.otf`), and offline vector Mermaid diagrams (`pele_dart` + `vector_graphics`) to `MarkdownView` and `MarkdownController` from `markdown_engine_flutter` (`^0.3.0`).
- `SirenMarkdownOptions` (`lib/siren_markdown_options.dart`) owns the parse options and the link and image policy every view of a file uses: GitHub's file rendering (`MarkdownOptions.github()`: GitHub heading slugs, normalized footnote labels) plus the syntax Siren draws beyond GitHub (definition lists, `==highlight==`, `~sub~`, `^sup^`, smart punctuation, `{#id}` heading ids, `*[ABBR]:` abbreviations, `\(...\)` and `\[...\]` math beside GitHub's math forms (`MarkdownMathSyntax.both`, GitHub's reading winning where they overlap), alerts at any depth, and GitHub's gemoji shortcodes plus `:check_mark:`, `:pin:`, `:clock:` and `:info:`, which only the compact table defines (`MarkdownEmojiSet.gemojiPlusCompact`)) and raw HTML read by the engine (`resolveHtml: true`) with the engine's tag set (`MarkdownHtmlTagSet.engine`): GitHub's tags plus `<abbr title>`, `<mark>`, `<u>`, `<small>`, `<cite>`, `<dfn>`, `<center>` and table `<caption>`, under GitHub's attribute, URL and dangerous-element rules. The engine's text of an HTML block is the text it draws, so find and rendered copy see that text, and HTML headings get a slug and an outline entry. A `<pre>` in an HTML block draws through the same code block view as a fence, in the bold, italic or underline of the HTML around it. `SirenImageBuilder` (`lib/siren_image_builder.dart`) draws every image the engine allows inside the box of the engine's `sizeMarkdownImage`, which owns GitHub's sizing rule: a percentage `width` takes that share of the content width, a pixel `width` enlarges a smaller file, `height` is the most an image grows to, and an image keeps its aspect ratio, except that one GitHub fetches through its image proxy with a whole-number `width` and `height` keeps the ratio of those sizes on a rounded fill. The builder gives the picture no size of its own and draws it with `markdownImageFit`.
- `OutlineView` (`lib/outline_view.dart`) reads headings from the engine's outline facet: a `MarkdownDocumentReader` parses the active text with `SirenMarkdownOptions.options` once per change, on a background isolate for long files with the outline and heading slugs resolved there (`resolveInBackground`), and a tap jumps through the deduplicated GitHub slug (`MarkdownController.scrollToAnchor`). Each outline item is a row, as GitHub's Outline lists every heading: a row draws its item's text with each run of whitespace made one space (`outlineRowText`), and an item with no text, such as an HTML heading that holds only an image, draws `untitledHeadingLabel` and jumps by its line when it has no slug.
- `RenderedView` sets `MarkdownRenderOptions(copyTextStyle: MarkdownTextStyle.rendered)`, so Select All and drag selections copy the browser-style rendered text, and keeps the engine's `virtualizeContainerItems` default: a top-level list of `MarkdownRenderOptions.virtualizedListMinItems` (16) or more items is built item by item as it scrolls in, each item its own semantics node. Find in File's reveal, Select All and copy, the Outline's and `#fragment` links' `scrollToAnchor`, and Global Search's `scrollToLine` reach an item that is not built (`test/long_list_test.dart`).
- An edit to a block between unchanged neighbours (a file changed on disk) keeps the block's `blockId` with a new `contentIdentity`, and the view keeps the block's row and the `State` of every builder widget inside it. Siren's builder states take their new node in `didUpdateWidget`: the code block view highlights its new code and the SVG loader loads its new source and applies only its latest load.
- Find in File (`AppState`, `lib/find_in_file_bar.dart`) owns the query, the active match and the count for both views, with one matching rule (`AppState.findInFilePattern`). In the Rendered view each mounted `RenderedView` attaches its `MarkdownController` to `AppState` for its file, and `AppState` uses the active file's controller only, clearing the highlights of the view it leaves on a tab switch. The engine does the rest: `MarkdownController.find` searches the rendered text of every block, built or not, and leaves out text drawn as a picture (formulas, Mermaid source, image alt text), so every counted match can be shown; `setHighlights` paints the matches in the theme's find colours, code blocks included because Siren's code block view draws its text with the engine's `MarkdownRichText`; and `revealMatch` opens a closed `<details>` and scrolls to the active match, sideways too inside a code block. The matches follow every new document the active controller publishes. The Raw view searches the source, paints `AppState.findInFileMatchRanges` over the highlighted source with `paintFindRanges` (`lib/find_highlight.dart`), which takes each match's text colour from the engine's `markdownTextOnFill`, and scrolls by line. The bar's own key handler takes `Enter`, `Shift+Enter` and `Esc` before the text input does, except while an input method is composing; a submit the text input sends is an Enter the handler left alone, so each press steps once.
- Code is highlighted by `highlightCode` (`lib/code_highlight.dart`), which both views call: the info string up to its first comma names the language, a diff is highlighted line by line and the front matter at the top of Markdown source as YAML or TOML, as GitHub does, and the last results are kept so a block that scrolls back into view is not parsed again. `lib/code_palette.dart` gives each class of node one of a fixed set of roles and each role its style per theme; every text colour reads on the code background at a contrast of 4.5 or more.
- The Raw view (`lib/raw_view.dart`) draws the source and its line-number gutter with one forced `StrutStyle`, so every line has the same height whatever glyphs it holds and a line jump is a multiplication. Line numbers are 1-based wherever they are passed around, in both views.
- `RenderedView` supplies `MarkdownBuilderDelegates` for code blocks and images. A code block has a header with its language and a copy button, and draws its highlighted text in the engine's `MarkdownHorizontalOverflowBox`, so a line wider than the page scrolls sideways, with a tab stop every eight columns (`codeTabStops`). `SirenImageBuilder` (`lib/siren_image_builder.dart`, wired as `MarkdownBuilderDelegates.imageRequestBuilder`) handles local/workspace relative path resolution, SVG vector compilation (`SirenSvg`, `lib/siren_svg.dart`), network images through the `SirenImageFetcher` that `AppState` holds (`lib/siren_image_fetcher.dart`: one request per address, the recent ones kept until the file is reloaded), and `ImageZoomDialog` lightbox triggers on images outside a live link (`MarkdownImageRequest.linkDestination`), leaving images the image policy refuses to the engine's placeholder, plus `onTapMermaid` opening `MermaidZoomDialog` (`lib/mermaid_zoom_dialog.dart`) for drag-to-pan zoom, 3x PNG clipboard copy, and `.svg`/`.png` export. `SirenImageBuilder` names an image once (`_ImageSemantics.nameOf`: its alt, else its title, each trimmed): outside a live link the image is a node of its own with the image flag under that name, and inside one it leaves its own semantics out and adds the name to the link's node as a plain label with no image flag (`_ImageSemantics`), since macOS and Windows announce a node holding both flags as an image and drop the link.
- `lib/main.dart` registers the `NewCMMath (tex_math_flutter)` GUST font license from `packages/tex_math_flutter/assets/fonts/GUST-FONT-LICENSE.txt` in Flutter's `LicenseRegistry` and pre-warms `MarkdownBuiltInRenderers.warmUp()`. `MainApp` sets `themeAnimationDuration: Duration.zero`, and `RenderedView` reads its `MarkdownThemeData` from `SirenTheme.markdownTheme`, so Light/Dark theme switching completes with zero re-parses. That theme has a transparent quote and table header, GitHub's muted text, a link colour apart from the window's accent, and the engine's translucent inline-code chip, which shows on any background. `RenderedView` puts it in the tree as a `MarkdownTheme`, where the image and code builders find it.
- For the GitHub Pages Docsify portal (`docs/index.html`), `tool/generate_docs_math.dart` and `tool/generate_docs_diagrams.dart` pre-render Light and Dark SVGs across `docs/*.md` into `docs/tex_math_svgs.js` and `docs/pele_diagrams.js`.

---

## 3. Directory Structure

```text
siren/
├── assets/             # Bundled application assets (images, ripgrep binary)
├── docs/               # User and developer documentation
├── lib/                # Flutter Dart source code
│   ├── app_state.dart             # Core application state & recent items persistence
│   ├── editor_tabs.dart           # Workspace tab bar with drag-and-drop & context menus
│   ├── file_explorer.dart         # Directory tree view
│   ├── file_search_modal.dart     # Quick Open (Cmd+P) dialog
│   ├── find_in_file_bar.dart      # In-document search bar
│   ├── global_search_view.dart    # Workspace full-text search
│   ├── home_screen.dart           # Main window scaffold, menus & shortcuts
│   ├── image_zoom_dialog.dart     # Interactive image lightbox viewer
│   ├── mermaid_zoom_dialog.dart   # Interactive zoom, pan & export Mermaid modal
│   ├── outline_view.dart          # Heading hierarchy tree
│   ├── raw_view.dart              # Raw Markdown source view with line gutter
│   ├── rendered_view.dart         # Virtualized Markdown preview backed by markdown_engine_flutter
│   ├── code_highlight.dart        # Syntax nodes of code by language: diffs, front matter & recent results
│   ├── code_palette.dart          # Light & dark colours of highlighted code
│   ├── find_highlight.dart        # Syntax-highlighted spans & the raw view's Find in File range painter
│   ├── lru_map.dart               # Map that keeps the entries used last
│   ├── siren_image_builder.dart   # Local/workspace image lookup, SVG badge compiler & lightbox hook
│   ├── siren_image_fetcher.dart   # Network images, one request per address, SVG or raster by content
│   ├── siren_svg.dart             # SVG compiler & its natural size
│   ├── siren_markdown_options.dart# Parse options & link/image policy shared by every view
│   └── theme.dart                 # Light & dark theme extensions
├── macos/              # macOS native Runner project
└── test/               # Automated unit and widget test suite
```

---

## 4. Development & Testing

### Prerequisites
- Flutter SDK `^3.47.0` (Dart `^3.13.0`)
- macOS 12.0 or newer
- Xcode and Command Line Tools

### Setup and Running
```bash
# Clone the repository
git clone https://github.com/tkinnis/siren.git
cd siren

# Install dependencies
flutter pub get

# Run on macOS desktop
flutter run -d macos
```

### Running Tests
Siren includes extensive unit and widget tests covering Markdown parsing, tab management, fuzzy matching, line number alignment, and history navigation:

```bash
# Run all unit and widget tests
flutter test

# Run static analysis
flutter analyze
```
