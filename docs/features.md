---
title: Siren Features Overview
category: User Manual
tags: [features, preview, mermaid, search, navigation]
---

# Siren Features Overview

This guide provides a detailed walkthrough of all the features and capabilities offered by **Siren**.

---

## Feature Matrix

| Category | Feature | Description | Access / Shortcut |
| :--- | :--- | :--- | :--- |
| **Rendering** | **GitHub Alerts** | 5 color-coded alert levels (`[!NOTE]`, `[!TIP]`, `[!IMPORTANT]`, `[!WARNING]`, `[!CAUTION]`) with custom icons | Automatic |
| | **LaTeX Mathematics** | Pure-Dart OpenType `MATH` typography (`tex_math_flutter` with bundled `NewCMMath-Regular.otf`) supporting inline baseline alignment (`$...$`), horizontally scrollable display equations (`$$...$$`), `SelectionArea` copy-as-LaTeX, clickable `\href` links, and error span diagnostics | `$...$`, `$$...$$`, `\(...\)`, `\[...\]`, ```` ```math ```` fences |
| | **Mermaid Diagrams** | Pure-Dart `pele_dart` offline vector diagrams across all 33 standard, beta, and specialized Mermaid diagram families with proportional scaling, zoom/pan modal, and PNG/SVG export | ````mermaid```` code fences / Click diagram |
| | **YAML Frontmatter & Footnotes** | Structured metadata card with pill badges for leading `---` YAML frontmatter (toggleable in Settings) and GitHub-styled hyperlinked footnotes (`[^1]`) | Automatic / `Cmd + ,` |
| | **Image Lightbox** | Click any local or network Markdown image to inspect in an interactive zoom & pan lightbox | Click image |
| | **Code Syntax Highlighting** | Multi-language syntax coloring in the system's monospace font, diffs and front matter included as on GitHub, with sideways scrolling for long lines, tab stops every 8 columns, selectable text and one-click copy | Fenced code blocks |
| | **Embedded GFM HTML** | Native rendering for `<kbd>`, `<br>`, `<details>`/`<summary>`, `<table>`, `<ul>`/`<ol>`/`<dl>`, `<picture>` dark/light media, sized `<img>` & vector SVG badges, `<a href>`, `<p align="center">`, `<sub>`/`<sup>`/`<mark>`/`<abbr>`, and hidden `<!-- comments -->` | Automatic |
| | **Extended Formatting** | Text highlighting (`==text==`), subscript (`~sub~`), superscript (`^sup^`), tables, task lists | Extended syntax |
| **Viewer Modes** | **Rendered Preview** | Rich typography, interactive links, and diagram rendering | `Cmd + E` (Toggle) |
| | **Raw Source View** | Syntax-colored raw Markdown in the system's monospace font with an aligned line number gutter | `Cmd + E` (Toggle) |
| **Navigation** | **Document Outline** | Auto-extracted heading hierarchy (`#` through `######`) with instant section jump | Sidebar tab / `Cmd + Ctrl + O` |
| | **File Explorer** | Tree browsing with full support for hidden directories (`.github`, `.docs`) and hidden files | Sidebar tab / `Cmd + Shift + E` |
| | **Multi-Tab Workspace** | Drag-and-drop tab reordering, tab context menus, strict single-tab invariant, and closed tab restoration | Tabs / `Cmd + Shift + T` |
| | **Navigation History** | Back and Forward history traversal with disabled bound indicators and `File > Open Recent` menu | Toolbar / `Cmd + [` / `Cmd + ]` |
| **Search** | **Workspace Ripgrep** | Embedded binary full-text search across thousands of files with match counts | `Cmd + Shift + F` |
| | **Quick Open** | Background isolate fuzzy finder for instant file switching | `Cmd + P` |
| | **In-File Find** | Active document search with regex support, match counter, and next/prev jumps | `Cmd + F` / `Cmd + G` |
| **Appearance** | **Light & Dark Themes** | Instant toggling between System, Light, and Dark themes with tailored typography, math colors, and syntax highlighting | Toolbar icon / `Cmd + Shift + D` |
| | **Settings Configuration** | Modal dialog (`Cmd + ,`) to set default theme mode, toggle YAML frontmatter visibility, and customize regex file indexing patterns | `Cmd + ,` |
| **Desktop Integration** | **Live File Watching** | Monitors open documents on disk and auto-reloads upon external edits | Automatic / `Cmd + R` |
| | **Finder Drag & Drop** | Drag files or folders directly into the window to open immediately | Drag & drop |
| | **Desktop About & Licenses** | Native modal dialog with Siren branding and aligned 2-column license browser | App menu > About Siren |

---

## 1. Dual-Mode Markdown Viewer

Siren lets you inspect Markdown files in two distinct modes, toggleable at any time via `Cmd+E` or the toolbar toggle button:

### Rendered Mode
- Virtualized, typography-focused Markdown rendering compliant with CommonMark `0.31.2` and GFM `0.29.0.gfm.13` via [`markdown_engine_flutter`](https://pub.dev/packages/markdown_engine_flutter), with instant Light/Dark theme switching and zero re-parses.
- A long top-level list (16 items or more) is drawn item by item as it scrolls into view, so a file holding a list of thousands of items opens without laying out the whole list. Find in File, Select All, the Outline, `#section` links and Global Search results reach items that have not been drawn yet.
- Select All (`Cmd+A`) and drag selections copy the text as it reads on screen, the way a browser copies a rendered page: a paragraph wrapped over several source lines copies as one line and alert titles are included. A raw HTML block (`<table>`, `<p align="center">`, `<picture>`) copies as the text it draws, not its tags.
- Files render as GitHub renders a repository file: GitHub heading anchors for Markdown headings (so `#section` links written for GitHub land on the same heading; a raw HTML `<h1>`-`<h6>` gets one too, and an Outline entry) and case-insensitive footnote labels. Emoji shortcodes expand as GitHub expands them (the gemoji set: `:sparkles:`, `:rocket:`, `:white_check_mark:`), plus `:check_mark:`, `:pin:`, `:clock:` and `:info:`, which GitHub leaves as typed. Siren also keeps the syntax GitHub leaves as text: definition lists, `==highlight==`, `~sub~` / `^sup^`, smart punctuation, `{#custom-id}` heading ids, `*[ABBR]:` abbreviations, `\(...\)` / `\[...\]` math beside GitHub's `$...$`, `$$...$$` and ```` ```math ```` forms, alerts nested in lists, and raw HTML GitHub drops: `<abbr title>`, `<mark>`, `<u>`, `<small>`, `<cite>`, `<dfn>`, `<center>` and table `<caption>`. Other raw HTML reads as GitHub reads it, tags and attributes outside GitHub's sets removed, so a `style` attribute does not align a block where `align` does; the tags GitHub filters (`<script>`, `<style>`, `<iframe>`, `<textarea>`, `<title>`, `<xmp>`, `<noembed>`, `<noframes>`, `<plaintext>`) show as typed text in a paragraph, as on GitHub, and are removed with their content in an HTML block, and inline tags nested more than 64 deep show as typed text past that depth.
- Extended Markdown syntax support including **GitHub Alerts**, **LaTeX Math**, **YAML Frontmatter**, **Footnotes (`[^1]`)** with inline monochrome back-links (`↩︎`), **Embedded GFM HTML** (`<kbd>`, `<details>`/`<summary>`, `<table>`, `<dl>`, `<picture>` dark/light media, sized `<img>` & vector SVG badges, `<p align="center">`, `<br>`), and **Mermaid Diagrams**.
- **Pure-Dart OpenType MATH LaTeX Rendering**: Inline (`$...$`, `$$...$$`, `\(...\)`) and display (`$$...$$` lines, `\[...\]` lines, ```` ```math ```` fences) equations are typeset natively in pure Dart via `tex_math_flutter` and the bundled `NewCMMath-Regular.otf` font with zero WebView or JavaScript runtime dependencies, providing alphabetic inline baseline alignment, horizontal overflow scrolling on wide equations, `SelectionArea` copy-as-LaTeX, clickable `\href` links, `TexMathErrorWidget` span diagnostics, and instant Light/Dark theme switching with cached layouts and glyph paths.
- **Pure-Dart Vector Mermaid Diagrams**: Diagrams are laid out and rendered offline in pure Dart via `pele_dart` and compiled into native Flutter vector graphics (`vector_graphics`) with zero WebView or JavaScript runtime dependencies, scaling proportionally with document font zoom (`+` / `-`, `Cmd+=` / `Cmd+-` / `Cmd+0`), showing hover **Zoom** / **Copy** actions, and supporting an interactive **Zoom & Pan Inspector** with **Copy Image (PNG)** and **Export (SVG / PNG)** when clicked.
- **Code Blocks**: A line wider than the page scrolls sideways inside its block instead of wrapping, tabs stop every 8 columns, and each block has its language and a **Copy** button above it. ```` ```diff ```` blocks color added, removed and changed lines, and front matter inside a ```` ```markdown ```` block reads as the YAML or TOML it is, as on GitHub.
- **Images as GitHub Sizes Them**: `<img>` takes its `width` in pixels or as a share of the page, with `height` as the most it grows to; see the [Markdown Syntax Guide](markdown-guide.md).
- **Image Lightbox**: Click any rendered local or network image to open it in an interactive zoom and pan lightbox modal.
- Full support for interactive clickable relative links, images, tables, and task lists.
- Smooth anchor navigation when clicking heading links.

![Siren Rendered View](screenshots/siren_comprehensive_rendered.png)

![Siren Mermaid Inspector](screenshots/siren_mermaid_viewer.png)

![Siren LaTeX Math Examples](screenshots/siren_latex_math.png)

### Raw Mode
- Full raw Markdown source view with a dedicated, aligned **line number gutter**.
- The system's monospace font in the same size, colors and background as a code block, with tab stops every 8 columns, front matter colored as YAML or TOML, and a gutter as wide as the document's line count needs.
- Opening a Global Search result scrolls to its line.

![Siren Raw View](screenshots/siren_raw_view.png)

---

## 2. Document Outline & Sidebar Navigation

The collapsible sidebar (`Cmd+B` to toggle) provides three views accessible via a tab bar (`Cmd+Shift+E` for Explorer, `Cmd+Ctrl+O` for Outline, `Cmd+Shift+F` for Search):

### Outline View
- Automatically parses the heading structure (`#` H1 through `######` H6) of the currently active document (ignoring headings inside code fences or YAML frontmatter), on a background thread for long files so typing, scrolling and tab switches never wait on it.
- Renders an interactive tree with heading levels, font weights, and indentations.
- Clicking any heading instantly scrolls the document directly to that section, through the same GitHub-style anchor a `[link](#section)` uses, so repeated headings (`Overview`, `Overview`) each land on their own section.
- Each heading is listed on one line. A heading with no text, such as an HTML heading that holds only an image (an image's alt text is not heading text, as on GitHub), is listed as *Untitled heading*, where GitHub's Outline shows a blank row.

![Siren Outline View](screenshots/siren_outline_view.png)

### File Explorer
- Displays a folder tree of the currently opened workspace root directory (`Cmd+L` to focus with keyboard arrows).
- Lists all folders and Markdown files (`.md`, `.markdown`).
- **Hidden Files & Folders**: Supports viewing and browsing hidden directories (e.g. `.github`, `.notes`) and hidden markdown files (files starting with `.`).
- **Context Menus**: Right-click any item to **Show in Finder**, **Copy Path**, or **Copy Relative Path**.
- **Drag & Drop**: Drag files or folders directly from Finder into Siren to open them or switch the workspace root.

---

## 3. Multi-Tab Workspace & Navigation History

Siren features a multi-tab document workspace designed for fluid multitasking:

### Tab Reordering & Context Menus
- Drag and drop tabs horizontally to reorder them to your preferred arrangement.
- Right-click any tab to **Close**, **Close Others** (`Cmd+Option+W`), **Close All** (`Cmd+Shift+W`), **Show in Finder**, **Copy Path**, or **Copy Relative Path**.

### Strict Single-Tab Invariant
- A file is never opened more than once. Whether opening a file from the File Explorer, following a link, using Quick Open, or navigating history, Siren always focuses the existing tab rather than creating duplicates.

### History Back / Forward & Open Recent
- Dedicated **Back** and **Forward** toolbar buttons (`Cmd+[` / `Cmd+]`) track your navigation trajectory.
- **Boundary Indication**: The Back and Forward buttons visually dim with reduced opacity and a basic mouse cursor when you have reached the start or end of history.
- **Smart History Pruning**: When you close a tab, it is removed from history so that navigating back never re-opens closed files unexpectedly.
- **Open Recent Menu**: Access recently opened Markdown files and workspace directories directly from **File > Open Recent**.

### Reopening Closed Tabs
- Press `Cmd+Shift+T` to instantly restore recently closed tabs in reverse order.

---

## 4. Search and Quick Navigation

Siren provides three levels of search for finding information instantly:

### Quick Open (`Cmd+P`)
- Modal fuzzy file finder powered by Dart background isolates.
- Fast multi-term subsequence matching, boundary matching (`fb` matches `foo_bar`), and camelCase matching.
- Search across thousands of files without UI stutter or latency.

![Siren Quick Open](screenshots/siren_quick_open.png)

### Global Workspace Search (`Cmd+Shift+F`)
- Fast multi-file full-text search powered by an embedded Ripgrep engine.
- Groups search matches by file with expandable result listings and line numbers.
- Click any match to open the file and jump directly to that line.

![Siren Ripgrep Search](screenshots/siren_search_view.png)

### Find in File (`Cmd+F`)
- Integrated in-document search bar over the active view: the Rendered view searches the text as rendered (link targets and Markdown markup are not matched), the Raw view searches the source. `Cmd+F` keeps the current view.
- In the Rendered view a raw HTML block (`<table>`, `<p align="center">`, `<picture>`) is searched as the text it draws, so tag names and attribute values do not match; what is drawn as a picture, the LaTeX of a formula, the source of a Mermaid diagram and an image's alt text, is not searched. The Raw view finds all of them.
- Case-insensitive matching; a search opened from Global Workspace Search with its Regex toggle on matches as a regular expression.
- Every match is highlighted and the active one stands out, code blocks included; in the Rendered view this includes matches in parts of a long document or a long list that have not been drawn yet and inside collapsed `<details>` sections, which open when their match becomes active.
- Real-time match count badge (`3 of 12`).
- Jump between matches with `Enter` / `Cmd+G` (Next) and `Shift+Enter` / `Cmd+Shift+G` (Previous), wrapping at either end. The search field stays focused while you step, from the keyboard or with the arrow buttons, so `Enter` keeps stepping (hold it to repeat) and `Esc` closes the bar.
- Automatic scrolling that brings the active match into view, sideways too in a code block with long lines.

---

## 5. Live File System Watching

- Background file watcher monitors open files for changes on disk.
- If an open file is updated or saved externally, Siren automatically reloads and re-renders the document in real time, redrawing the blocks that changed; Find in File's matches and highlights follow the new text.
- Handles atomic saves and temporary file replacement transparently.

---

## 6. Native macOS Desktop Experience & Settings

- **Native Modal Dialogs**: Clean, modern floating dialogs for Settings and About Siren that respect macOS window buttons and title bar geometry.
- **Desktop Open Source License Browser**: Filterable master-detail view for reviewing third-party dependency licenses with selectable monospace typography.
- **Theme Support**: High-contrast, dark and light themes crafted according to macOS Human Interface Guidelines.
- **Persistent State**: Window size, position, active tabs, and preferences persist seamlessly across application restarts.

### Light & Dark Themes

Siren natively supports **System**, **Light**, and **Dark** themes. Instantly switch between Light and Dark modes at any time with `Cmd+Shift+D` or via the toolbar moon/sun button. Mathematical typography, syntax highlighting for code blocks, and Markdown alerts recolor dynamically with zero animation lag to maintain optimal legibility and contrast in any environment.

![Light and Dark Theme Support](screenshots/siren_theme_split.png)

### Settings Dialog (`Cmd+,`)

The Settings dialog provides user configuration:
- **Appearance (Theme Mode)**: Choose between System (automatic adaptation to macOS settings), Light, or Dark.
- **Show YAML Frontmatter in Preview**: Toggle whether leading `---` YAML frontmatter blocks are displayed as a structured metadata card in Preview mode (enabled by default).
- **File Indexing Patterns (Regex)**: Customize which files and directories are indexed for Quick Open and Workspace Search. Add regular expressions targeting file names or entire paths to explicitly include or exclude patterns (e.g. `^node_modules$`, `build/`).

| Desktop Settings Dialog | Desktop About Siren Dialog |
| :---: | :---: |
| ![Settings Dialog](screenshots/siren_settings_dialog.png) | ![About Siren](screenshots/siren_about_dialog.png) |

| Open Source Licenses Browser |
| :---: |
| ![Licenses Viewer](screenshots/siren_licenses_view.png) |
