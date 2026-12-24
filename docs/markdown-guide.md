---
title: Markdown Syntax Guide
category: User Manual
tags: [commonmark, gfm, html, latex, mermaid, frontmatter, footnotes]
---

# Markdown Syntax Guide

This guide details all standard and extended Markdown syntax supported by **Siren**.

---

## 1. GitHub-Style Alerts

Siren supports GitHub-style blockquote alerts with dedicated icons, left borders, and contextual background styling:

### Note Alert
```markdown
> [!NOTE]
> Useful information that users should know, even when skimming.
```
> [!NOTE]
> Useful information that users should know, even when skimming.

### Tip Alert
```markdown
> [!TIP]
> Helpful advice or shortcuts for doing things faster or more easily.
```
> [!TIP]
> Helpful advice or shortcuts for doing things faster or more easily.

### Important Alert
```markdown
> [!IMPORTANT]
> Key information crucial for users to achieve their goal.
```
> [!IMPORTANT]
> Key information crucial for users to achieve their goal.

### Warning Alert
```markdown
> [!WARNING]
> Urgent info that needs immediate user attention to avoid problems.
```
> [!WARNING]
> Urgent info that needs immediate user attention to avoid problems.

### Caution Alert
```markdown
> [!CAUTION]
> Advises about risks or negative outcomes that could occur.
```
> [!CAUTION]
> Advises about risks or negative outcomes that could occur.

---

## 2. LaTeX Mathematics

Siren renders LaTeX mathematical formulas natively in pure Dart using `tex_math_flutter` with OpenType `MATH` layout (`NewCMMath-Regular.otf`), inline baseline alignment, copy-as-LaTeX selection, and MathJax-aligned TeX packages.

- **Comprehensive Examples**: Browse the **[LaTeX Math Examples Gallery](latex-examples.md)** for inline baseline alignment, tables, matrices, multi-line alignments, `multline`, macros, `mhchem`, `physics`, `units`, `bussproofs`, `\href` links, overflow scrolling, and error diagnostics.

### Inline Math
Enclose formulas in single dollar signs:
```markdown
Euler's formula states that $e^{i\pi} + 1 = 0$, and mass-energy equivalence is $E = mc^2$ where $c \approx 3 \times 10^8 \text{ m/s}$.
```
Euler's formula states that $e^{i\pi} + 1 = 0$, and mass-energy equivalence is $E = mc^2$ where $c \approx 3 \times 10^8 \text{ m/s}$.

### Display / Block Math
Enclose formulas in double dollar signs on their own lines:
```markdown
$$
\int_{-\infty}^{\infty} e^{-x^2} dx = \sqrt{\pi}
$$
```
$$
\int_{-\infty}^{\infty} e^{-x^2} dx = \sqrt{\pi}
$$

### Other Math Delimiters
Siren reads every math form GitHub reads and the LaTeX delimiters beside them: inline `$$...$$`, a code span between dollar signs (shown in the example below), a fenced `math` code block (```` ```math ```` or `~~~math`) as display math, inline `\(...\)` and display `\[...\]` on their own lines. Where the forms overlap, GitHub's reading wins: a `\(...\)` with a `$...$` span, a link, an image, a code span or raw HTML between its delimiters is not math and reads as the text `(...)`.
````markdown
Inline \(a^2 + b^2 = c^2\) and $`\sqrt{2}`$.

\[
\sum_{k=1}^{n} k = \frac{n(n+1)}{2}
\]

```math
e^{i\theta} = \cos\theta + i\sin\theta
```
````

---

## 3. Mermaid Diagrams

Siren renders all 33 standard, beta, and specialized Mermaid diagram families offline in pure Dart using `pele_dart` and compiles them into native vector graphics (`vector_graphics`) with fenced code blocks labeled `mermaid`.

- **Proportional Scaling**: Increasing or decreasing the document font size via the `+` / `-` toolbar buttons (`Cmd+=` / `Cmd+-` / `Cmd+0`) scales Mermaid diagrams proportionally while remaining crisp at any resolution.
- **Interactive Zoom, Pan & Export Viewer**: Click any rendered diagram (or the hover **Zoom** button) to open it in a dedicated modal viewer supporting up to `1000%` magnification, drag-to-pan, trackpad pinch-to-zoom, Fit-to-Window, **Copy Diagram Image (PNG)** to the macOS clipboard, **Export Diagram (SVG / PNG)** to disk, and **Copy Mermaid Source**.
- **Comprehensive Examples**: Browse the **[Mermaid Diagram Examples Gallery](mermaid-examples.md)** for examples across flowcharts, sequence, class, state, ER, user journey, Gantt, pie, quadrant, requirement, GitGraph, C4, mindmap, timeline, Sankey, XY chart, block, packet, kanban, architecture, radar, treemap, Venn, railroad (`railroad-diagram`, `railroad`, `ebnf`, `bnf`), TreeView, Ishikawa, Cynefin, Wardley map, event modeling, agentflow, use case, swimlane, and info diagrams.

### Flowcharts
```mermaid
graph TD
    A[Start] --> B{Is it Markdown?}
    B -- Yes --> C[Render in Siren]
    B -- No --> D[Open Raw View]
    C --> E[Done]
    D --> E
```

### Sequence Diagrams
```mermaid
sequenceDiagram
    autonumber
    User->>Siren: Open File (Cmd+O)
    Siren->>File System: Read File Content
    File System-->>Siren: Raw Content
    Siren->>Parser: Inject Anchors & Parse
    Parser-->>Siren: Processed Document
    Siren-->>User: Rendered View with Outline
```

---

## 4. YAML Frontmatter & Footnotes

### YAML Frontmatter
Documents starting on line 1 with a `---` YAML frontmatter block are automatically parsed and displayed as a structured **Frontmatter** metadata card at the top of Preview mode (as seen at the very top of this guide), with list/array entries rendered as pill badges. You can toggle frontmatter visibility at any time in **Settings (`Cmd+,` → Show YAML Frontmatter in Preview)**.

```markdown
---
title: Architecture Specification
author: Platform Team
status: Approved
tags: [macos, flutter, markdown]
---
```

### Footnotes
Siren supports GitHub Flavored Markdown footnotes using `[^id]` inline references and `[^id]: ...` definitions. Inline citations (`[1]`) are hyperlinked to jump directly to the GitHub-style separated footnotes section at the bottom of the page, and each footnote's `↩︎` return link jumps back to its citation:

```markdown
Siren compiles Mermaid diagrams into native vector bytecode[^1] and supports named references[^note].

[^1]: Powered by `pele_dart` and `vector_graphics_compiler`.
[^note]: Footnote definitions are collected and numbered at the bottom of the rendered document.
```

Siren compiles Mermaid diagrams into native vector bytecode[^1] and supports named references[^note].

[^1]: Powered by `pele_dart` and `vector_graphics_compiler`.
[^note]: Footnote definitions are collected and numbered at the bottom of the rendered document.

---

## 5. Text Formatting & Extensions

### Highlighting
Wrap text in double equals signs to highlight:
```markdown
==Highlighted text== for emphasizing critical terms.
```
==Highlighted text== for emphasizing critical terms.

### Subscript & Superscript
- Subscript (chemical formulas): `H~2~O, C~6~H~12~O~6~` produces H~2~O, C~6~H~12~O~6~
- Superscript (exponents): `E = mc^2^, 2^10^ = 1024` produces E = mc^2^, 2^10^ = 1024
- Combined notation: `X^2^~i~` produces X^2^~i~

### Emoji Shortcodes
Siren expands every shortcode GitHub expands (the gemoji set, such as `:rocket:`, `:sparkles:`, `:white_check_mark:` and `:smiley:`) to the same emoji GitHub draws, plus four GitHub leaves as typed: `:check_mark:` (✔️), `:pin:` (📌), `:clock:` (🕐) and `:info:` (ℹ️). A shortcode GitHub draws as an image, such as `:octocat:`, and any unknown shortcode stay as typed.
```markdown
:sparkles: :rocket: :white_check_mark: :smiley: :check_mark:
```
:sparkles: :rocket: :white_check_mark: :smiley: :check_mark:

### Heading Anchors
Every Markdown heading (`#` or setext) gets the anchor GitHub gives it (lowercased, punctuation removed, spaces as `-`, a repeated heading numbered `-1`, `-2`, ...), so a `[link](#heading-anchors)` written for GitHub jumps to the same heading in Siren. The name of `:check_mark:`, `:pin:`, `:clock:` or `:info:` stays in the anchor, as on GitHub, which leaves those four typed: `## :pin: Notes` is `#pin-notes`. A `{#custom-id}` after a heading sets its anchor explicitly. A raw HTML heading (`<h1 align="center">`) gets an anchor and an Outline entry too, from the same numbering, so `<h1>Intro</h1>` above `## Intro` gives `#intro` and `#intro-1`. An image's alt text is not part of a heading's text, as on GitHub, so a heading that holds only an image, such as a README's `<h1 align="center"><img src="logo.png"></h1>`, has no text: the Outline lists it, as GitHub's Outline does, under the label *Untitled heading*. A heading whose text a `<br>` breaks over lines is listed on one line.

### CommonMark Line Breaks
In accordance with the CommonMark specification:
- **Soft Line Break**: A single newline in a paragraph joins words with a space.
- **Hard Line Break**: End a line with two spaces or a backslash `\` to create an explicit line break.

---

## 6. Standard Markdown

### Typography
- **Bold text** with asterisks or underscores (`**Bold text**`).
- *Italic text* for emphasis (`*Italic text*`).
- ***Bold and italic combined*** (`***Bold and italic combined***`).
- ~~Strikethrough~~ for deprecated content (`~~Strikethrough~~`).
- `Inline code snippet` for functions and identifiers.

### Headings
```markdown
# Heading 1 (Document Title)
## Heading 2 (Major Section)
### Heading 3 (Subsection)
#### Heading 4
##### Heading 5
###### Heading 6
```

### Lists
#### Unordered Lists
```markdown
- Bullet point item
- Another item
  - Indented sub-item
```
- Bullet point item
- Another item
  - Indented sub-item

#### Ordered Lists
```markdown
1. First step
2. Second step
   1. Sub-step A
   2. Sub-step B
```
1. First step
2. Second step
   1. Sub-step A
   2. Sub-step B

#### Task Lists
```markdown
- [x] Initial design review
- [x] Implement outline view
- [ ] Write integration test
```
- [x] Initial design review
- [x] Implement outline view
- [ ] Write integration test

### Tables
```markdown
| Command | Shortcut | Description |
| :--- | :---: | :--- |
| Quick Open | `Cmd+P` | Fuzzy search files |
| Find in File | `Cmd+F` | Search current document |
| Global Search | `Cmd+Shift+F` | Full-text search across workspace |
```

| Command | Shortcut | Description |
| :--- | :---: | :--- |
| Quick Open | `Cmd+P` | Fuzzy search files |
| Find in File | `Cmd+F` | Search current document |
| Global Search | `Cmd+Shift+F` | Full-text search across workspace |

### Code Blocks
Fenced code blocks support syntax highlighting with language identifiers and a one-click **Copy** button:

```dart
void main() {
  final app = SirenApp();
  app.run();
}
```

The language is the first word after the fence, in any case and up to a comma, so `Dart` and `dart,linenos` are both Dart. A line wider than the page scrolls sideways inside its block, and a tab moves to the next multiple of 8 columns, while the copied text keeps the tab. A `diff` block colors added, removed and changed lines:

````markdown
```diff
@@ -1,2 +1,2 @@
-  final app = SirenApp();
+  final app = SirenApp(theme: theme);
   app.run();
```
````

```diff
@@ -1,2 +1,2 @@
-  final app = SirenApp();
+  final app = SirenApp(theme: theme);
   app.run();
```

### Images & Click-to-Zoom Lightbox
Local and network Markdown images (`![alt](path/to/image.png)`) render inline. A raster image, local, embedded or from the network, can be clicked to open in an interactive **Image Viewer** lightbox with pan and zoom controls (click the image below to try it); an image inside a link follows the link instead, and a screen reader reads it as one link named by the image's alt text (or its title when the alt is empty):

```markdown
![Siren Rendered View](screenshots/siren_comprehensive_rendered.png)
```

![Siren Rendered View](screenshots/siren_comprehensive_rendered.png)

An `<img>` tag sizes an image as GitHub does:

- A pixel `width` is the width the image draws at, up to the width of the page, and enlarges a smaller file.
- A percentage `width`, such as `width="50%"`, takes that share of the content width.
- `height` is the most the image grows to. The image keeps its aspect ratio, so its width shrinks when `height` limits it.
- An image GitHub fetches through its image proxy, such as one on another site, keeps the ratio of its `width` and `height` when both are whole numbers of pixels, on a rounded fill that shows where the picture does not reach.

### Relative Document Links
Relative Markdown links automatically open target documents in Siren:
```markdown
Check out the [Features Guide](features.md) or [Keyboard Shortcuts](shortcuts.md).
```
Check out the [Features Guide](features.md) or [Keyboard Shortcuts](shortcuts.md).

If the target document is already open in a tab, Siren switches directly to that tab.

---

## 7. Embedded HTML (GFM)

Siren natively parses and renders the full GitHub Flavored Markdown HTML tag set used in project `README.md` files and technical specifications.

Siren reads raw HTML as GitHub does: a tag outside GitHub's set is dropped with its text kept, and attributes outside GitHub's attribute set (`style`, `class`, event handlers) are removed, so `align` aligns a block while `style="text-align: center"` does not. The exceptions are the tags GitHub filters, `<script>`, `<style>`, `<iframe>`, `<textarea>`, `<title>`, `<xmp>`, `<noembed>`, `<noframes>` and `<plaintext>`: in a paragraph they show as typed text, as on GitHub, and in an HTML block they are removed with their content. Inline tags nested more than 64 deep show as typed text past that depth. It also keeps the tags GitHub drops that Siren draws: `<abbr title>` tooltips, `<mark>`, `<u>`, `<small>`, `<cite>`, `<dfn>`, `<center>` and a table's `<caption>`. An HTML block reads as the text it draws, so Find in File and a rendered copy see that text, not its tags.

### Keyboard Keycaps (`<kbd>`)
Render native keycap badges with `<kbd>`:
```html
Press <kbd>Cmd</kbd> + <kbd>P</kbd> for Quick Open, or <kbd>Cmd</kbd> + <kbd>Shift</kbd> + <kbd>F</kbd> for Workspace Search.
```
Press <kbd>Cmd</kbd> + <kbd>P</kbd> for Quick Open, or <kbd>Cmd</kbd> + <kbd>Shift</kbd> + <kbd>F</kbd> for Workspace Search.

### Inline HTML Typography (`<sub>`, `<sup>`, `<mark>`, `<u>`, `<del>`, `<abbr>`, `<small>`, `<q>`, `<samp>`, `<var>`, `<br>`)
```html
Water is H<sub>2</sub>O, $2^{10}$ is 2<sup>10</sup> = 1024, <mark>highlighted terms</mark>, <u>underlined text</u>, <del>deprecated text</del>, <abbr title="GitHub Flavored Markdown">GFM</abbr>, <small>fine print</small>, <q>quoted text</q>, <samp>output</samp>, and <var>x</var>.
```
Water is H<sub>2</sub>O, $2^{10}$ is 2<sup>10</sup> = 1024, <mark>highlighted terms</mark>, <u>underlined text</u>, <del>deprecated text</del>, <abbr title="GitHub Flavored Markdown">GFM</abbr>, <small>fine print</small>, <q>quoted text</q>, <samp>output</samp>, and <var>x</var>.

Use `<br>` inside Markdown table cells for multi-line entries:

| Area | Shortcuts |
| :--- | :--- |
| **Navigation** | <kbd>Cmd</kbd> + <kbd>[</kbd> Back<br><kbd>Cmd</kbd> + <kbd>]</kbd> Forward |
| **View Modes** | <kbd>Cmd</kbd> + <kbd>E</kbd> Toggle Preview / Raw<br><kbd>Cmd</kbd> + <kbd>B</kbd> Toggle Sidebar |

### Centered Blocks, Sized `<img>`, SVG Badges, `<picture>` Theme Switching & `<a>` Links
Align hero sections and size images using `<p align="center">`, `<div align="center">`, `<h1 align="center">`, `<img width="..." height="...">` (sized as the Images section above describes), `<center>`, `<picture><source media="(prefers-color-scheme: dark)" ...>`, `<a href="...">`, and SVG badges (automatically detected via HTTP `Content-Type` / payload inspection and rendered at `3x` Retina resolution):

```html
<a href="https://flutter.dev/">
  <h1 align="center">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://docs.flutter.dev/logo_dark.png">
      <img alt="Flutter" src="https://docs.flutter.dev/logo.png">
    </picture>
  </h1>
</a>

<p align="center">
  <img src="../assets/images/app_icon.png" alt="Siren Logo" width="72" height="72" />
</p>

<p align="center">
  <strong>Centered HTML block with sized local assets, SVG badges, and clickable links.</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-3.47+-02569B?logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Platform-macOS-000000?logo=apple&logoColor=white" alt="macOS" />
  <img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License" />
</p>
```

<a href="https://flutter.dev/">
  <h1 align="center">
    <picture>
      <source media="(prefers-color-scheme: dark)" srcset="https://docs.flutter.dev/logo_dark.png">
      <img alt="Flutter" src="https://docs.flutter.dev/logo.png">
    </picture>
  </h1>
</a>

<p align="center">
  <img src="../assets/images/app_icon.png" alt="Siren Logo" width="72" height="72" />
</p>

<p align="center">
  <strong>Centered HTML block with sized local assets, SVG badges, and clickable links.</strong>
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-3.47+-02569B?logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Platform-macOS-000000?logo=apple&logoColor=white" alt="macOS" />
  <img src="https://img.shields.io/badge/License-MIT-blue.svg" alt="License" />
</p>

### HTML Tables (`<table>`), Lists (`<ul>`, `<ol>`), and Description Lists (`<dl>`)
Raw HTML tables (`<table>`, `<thead>`, `<tbody>`, `<tr>`, `<th>`, `<td>`, `<caption>`) and description lists (`<dl>`, `<dt>`, `<dd>`) render natively alongside Markdown content. A table's first `<caption>` draws as a centred paragraph directly above the table, as a browser draws it:

```html
<table>
  <tr>
    <th>Element</th>
    <th align="center">Category</th>
    <th>Example</th>
  </tr>
  <tr>
    <td><code>&lt;kbd&gt;</code></td>
    <td align="center">Inline</td>
    <td><kbd>Cmd</kbd> + <kbd>P</kbd></td>
  </tr>
  <tr>
    <td><code>&lt;details&gt;</code></td>
    <td align="center">Block</td>
    <td>Collapsible disclosure card</td>
  </tr>
</table>

<dl>
  <dt>Single-Tab Invariant</dt>
  <dd>Opening an already-open document focuses its existing tab instead of duplicating it.</dd>
  <dt>Offscreen Vector Engine</dt>
  <dd>Compiles Mermaid diagrams and SVG badges at Retina resolution without blocking the UI isolate.</dd>
</dl>
```

<table>
  <tr>
    <th>Element</th>
    <th align="center">Category</th>
    <th>Example</th>
  </tr>
  <tr>
    <td><code>&lt;kbd&gt;</code></td>
    <td align="center">Inline</td>
    <td><kbd>Cmd</kbd> + <kbd>P</kbd></td>
  </tr>
  <tr>
    <td><code>&lt;details&gt;</code></td>
    <td align="center">Block</td>
    <td>Collapsible disclosure card</td>
  </tr>
</table>

<dl>
  <dt>Single-Tab Invariant</dt>
  <dd>Opening an already-open document focuses its existing tab instead of duplicating it.</dd>
  <dt>Offscreen Vector Engine</dt>
  <dd>Compiles Mermaid diagrams and SVG badges at Retina resolution without blocking the UI isolate.</dd>
</dl>

### Collapsible Disclosure Sections (`<details>` & `<summary>`)
Create interactive expandable sections using `<details>` and `<summary>` (add `open` to start expanded):

```html
<details open>
  <summary>Expanded by Default (Click to Toggle)</summary>

  Nested **Markdown**, `inline code`, and lists render inside `<details>`:
  - Supports `open` attribute
  - Renders nested Markdown blocks
</details>

<details>
  <summary>Collapsed Troubleshooting Notes</summary>

  Use `<details>` blocks to keep long logs or secondary notes tidy until needed.
</details>
```

<details open>
  <summary>Expanded by Default (Click to Toggle)</summary>

  Nested **Markdown**, `inline code`, and lists render inside `<details>`:
  - Supports `open` attribute
  - Renders nested Markdown blocks
</details>

<details>
  <summary>Collapsed Troubleshooting Notes</summary>

  Use `<details>` blocks to keep long logs or secondary notes tidy until needed.
</details>

### HTML Comments (`<!-- ... -->`)
HTML comments (`<!-- hidden note -->`) are automatically stripped in Rendered Preview while remaining visible in **Raw View** (<kbd>Cmd</kbd> + <kbd>E</kbd>) and inside fenced/inline code blocks.
<!-- This HTML comment is hidden in Rendered View but visible in Raw View -->
