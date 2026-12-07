---
name: Mnevo
description: Compact native macOS clipboard history with an on-demand adjacent preview.
colors:
  selection: "rgb(10% 40% 82%)"
  history-surface: "rgb(16% 16% 16%)"
  preview-surface: "rgb(17% 17% 17%)"
  selected-text: "#ffffff"
  selected-shortcut: "rgb(100% 100% 100% / 85%)"
typography:
  title:
    fontFamily: "system-ui"
    fontSize: "14px"
    fontWeight: 600
  body:
    fontFamily: "system-ui"
    fontSize: "14px"
    fontWeight: 400
  shortcut:
    fontFamily: "system-ui"
    fontSize: "13px"
    fontWeight: 500
  empty:
    fontFamily: "system-ui"
    fontSize: "13px"
    fontWeight: 400
  label:
    fontFamily: "system-ui"
    fontSize: "12px"
    fontWeight: 400
  hint:
    fontFamily: "system-ui"
    fontSize: "11px"
    fontWeight: 400
rounded:
  panel: "12px"
  selection: "7px"
spacing:
  text-inset: "4px"
  adjacent-gap: "8px"
  header-gap: "10px"
  row-inset: "12px"
  outer-inset: "14px"
  preview-inset: "16px"
components:
  history-panel:
    backgroundColor: "{colors.history-surface}"
    rounded: "{rounded.panel}"
    width: "520px"
  history-row:
    typography: "{typography.body}"
    height: "30px"
  history-row-selected:
    backgroundColor: "{colors.selection}"
    textColor: "{colors.selected-text}"
    rounded: "{rounded.selection}"
    typography: "{typography.body}"
  image-row:
    height: "64px"
  search:
    typography: "{typography.body}"
  clear-all:
    typography: "{typography.label}"
  more:
    width: "24px"
  preview-panel:
    backgroundColor: "{colors.preview-surface}"
    rounded: "{rounded.panel}"
    width: "400px"
    padding: "16px"
---

# Design System: Mnevo

## Overview

**Creative North Star: "Compact clipboard history"**

Mnevo is a task-focused native macOS utility. Its pinned visual reference is a minimal Maccy-like dark popup: search above one history list, a clear blue selection, visible keyboard shortcuts, and a quiet footer. The content supplies the visual interest.

The popup supports quick scanning and copying. Larger content appears in one adjacent preview only when requested, keeping the history compact and memory use bounded. This document captures the implemented native interface; the Swift sources are authoritative for AppKit rendering and behavior.

**Key Characteristics:**
- Compact dark native popup with a single history list.
- Blue selection and right-aligned shortcuts for the first nine rows.
- Cached image thumbnails and one on-demand adjacent preview.
- System typography, semantic text colors, and native menus and alerts.

## Colors

The palette uses two close dark surfaces and one functional blue accent.

### Primary

- **Selection blue:** the selected history row; it carries keyboard and pointer selection equally.

### Neutral

- **History surface:** the main popup background.
- **Preview surface:** the slightly lighter adjacent preview background.
- **Selected text:** white title text, with a softer white shortcut.
- Unselected titles and preview text use AppKit `labelColor`. The title, unselected shortcuts, empty state, metadata, and footer hint use `secondaryLabelColor`. These remain semantic native colors under the forced `darkAqua` appearance; do not freeze them to guessed hex values.

The custom color values in frontmatter mirror the component values passed to Swift's calibrated color constructors. Their CSS representation is for portable documentation; AppKit remains the color-rendering authority.

## Typography

All interface text uses `NSFont.systemFont`. The frontmatter's `system-ui` is its portable counterpart. The implementation leaves line heights and letter spacing to the native font system.

- **Title:** semibold product name in the header.
- **Body:** regular search text, row titles, and selectable preview text.
- **Shortcut:** medium-weight, right-aligned row shortcuts.
- **Empty:** regular centered empty or no-results message.
- **Label:** regular Clear all action and preview metadata.
- **Hint:** smaller secondary footer status.

Row titles truncate in the middle so path and URL endings remain useful. Footer messages truncate at the end. Preview metadata wraps to at most three lines.

## Layout

Measurements in the native implementation are logical points; the frontmatter uses portable pixel strings for the same numeric values.

The history panel opens at a width of 520 points. It is borderless and resizable, with a declared minimum size of 420 × 280 points. After each list result, it requests a height equal to 90 points plus the row heights, with a 220-point floor and a ceiling of the smaller of 640 points or the visible screen height minus 60 points. AppKit also applies the panel's size constraints. Resizing preserves the top edge.

The header is 28 points high, placed 10 points below the top, with a 14-point leading inset and 12-point trailing inset. It contains the product name, expanding search field, and 24-point More control with 10-point gaps. The list spans the popup width and starts 8 points below the header. It uses an overlay scrollbar that hides when unnecessary, with no table header or visible scroll border.

Text rows are 30 points tall. Image rows are 64 points tall and contain a proportionally downscaled thumbnail in a 150 × 52-point frame. Titles and thumbnails begin 12 points from the row edge; the shortcut column is 44 points wide, inset 12 points from the right. Selection is inset 4 points horizontally and 1 point vertically.

The footer is 22 points high, with 14-point horizontal insets and a 9-point bottom inset. A native separator sits above it; Clear all is on the left and the flexible status is right-aligned.

The preview is 400 points wide and matches its parent history popup height, with a safety cap at visible screen height minus 40 points. It aligns to the parent's top edge where space permits. It opens 8 points to the left of history, moves to the right when the left side does not fit, and clamps to the screen with an 8-point margin. Content has 16-point insets; a separator and a 48-point metadata area sit below it. This is a desktop window layout, with no web or mobile breakpoints.

## Elevation & Depth

Both floating panels use AppKit's native window shadow (`hasShadow = true`). The application does not prescribe a CSS blur, opacity, or offset. Opaque dark surfaces, the slight tonal difference between history and preview, and the native shadows establish depth. Neither panel uses a material blur or a custom gradient.

## Shapes

Both panels have gently curved corners using the panel radius token. The history surface clips its contents to those corners. The blue selection has its own smaller radius and inset, leaving the outer panel silhouette visible. Native search controls, menus, alerts, separators, and SF Symbols retain their AppKit shapes.

## Components

### Search and header

Search is an `NSSearchField` with the placeholder “Search…” and the accessibility label “Search clipboard history.” It receives focus when history opens. Its native focus ring is disabled. Typing resets pagination and starts a 120-millisecond debounced search. Down Arrow moves focus to the first row; Return copies the selected result; Escape closes history.

The borderless More control uses the `ellipsis.circle` SF Symbol with the accessible name and tooltip “More options.” Its native menu contains newest and older page actions, delete, preview, pause/resume recording, storage information, About, and Quit. These actions are not a second navigation column.

### History rows

The single list selects its first result after loading. Pointer movement over a valid row selects that row. Text rows show a single title or the entry kind when the title is empty. Image rows substitute the thumbnail for the title, with a native photo symbol while the thumbnail is loading. Row accessibility labels include kind and title; the tooltip carries the full title.

A row click or Return copies the selected item, closes history, and returns to the previous application. The user then pastes with ⌘V. ⌘1–9 directly copies the matching visible row; the right-hand labels show “⌘ 1” through “⌘ 9”. Delete removes the selected entry.

### Footer and states

Clear all is a borderless text action. It opens a native confirmation alert before deleting saved history. The ordinary status is “Return to copy · ⌘V to paste.” The same area reports searching, copying, shortcut problems, or storage errors. Empty history says “Copy something to start your history.” An empty filtered result says “No matching items.”

### Adjacent preview

Only one preview exists at a time. A still pointer over a row for 2 seconds requests it; further movement before it opens restarts the timer. Moving to another row immediately dismisses the old preview and requires a new 2-second stillness interval before showing that row. Space, Right Arrow, or Preview Selected in More opens the selected preview immediately and focuses its text view, so long text can be scrolled and selected. Escape dismisses the preview and returns focus to history. Hiding history or changing results dismisses the preview.

Images scale proportionally down. Text is plain, read-only, selectable, and vertically scrollable, with a 4-point text-container inset. Metadata shows the kind, original and stored sizes, and available source or dimension details.

Thumbnail data is generated with a maximum dimension of 256 pixels and accepted only up to 128 KiB. Display preview images have a maximum dimension of 1024 pixels and are accepted only up to 4 MiB. Thumbnail caching is limited to 32 entries and 4 MiB of estimated decoded cost. The preview is loaded on demand and its image/text content is released on dismissal; full clipboard payloads are not needed to draw history rows.

## Do's and Don'ts

### Do:
- Do preserve the compact dark popup, one history list, and native system typography.
- Do reserve the blue fill for the selected row and retain the visible ⌘1–9 shortcuts.
- Do keep previews adjacent, singular, and loaded on demand.
- Do retain native semantic colors, accessible names, keyboard actions, and confirmation for clearing history.
- Do keep row thumbnails bounded and cached rather than decoding full clipboard images for the list.

### Don't:
- Don't replace the pinned compact popup with a dashboard, grid, or permanent inspector.
- Don't open pointer previews immediately; wait for 2 seconds of stillness.
- Don't render a full-resolution clipboard image as a row thumbnail or display preview.
- Don't add decorative color, gradients, or custom font dependencies to this utility surface.
