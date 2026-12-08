---
name: Mnevo
description: Compact native macOS clipboard history with an on-demand adjacent preview.
colors:
  selection: "#1A66D1"
  history-surface: "#292929"
  preview-surface: "#292929"
  selected-text: "#ffffff"
  selected-shortcut: "#ffffff"
typography:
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
  settings-top-inset: "24px"
  settings-side-inset: "26px"
  settings-group-gap: "12px"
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
  clear-history:
    typography: "{typography.label}"
  more:
    width: "24px"
  settings-toolbar:
    width: "620px"
  shortcut-recorder:
    typography: "{typography.shortcut}"
  preview-panel:
    backgroundColor: "{colors.preview-surface}"
    rounded: "{rounded.panel}"
    width: "400px"
    padding: "16px 16px 8px"
---

# Design System: Mnevo

## Overview

**Creative North Star: "Compact clipboard history"**

Mnevo is a task-focused native macOS utility. Its pinned visual reference is a minimal Maccy-like dark popup: search above one history list, a clear blue selection, visible keyboard shortcuts, and a quiet footer. The content supplies the visual interest.

The popup supports quick scanning and copying. Selecting a saved item copies it; the user then pastes with ⌘V in the destination app. Larger content appears in one adjacent preview only when requested, keeping the history compact and memory use bounded. A separate native Settings window adjusts shortcuts, preview behavior, storage, and appearance while preserving the compact dark Solid default. General and Appearance changes apply immediately and persist between launches; history limits use Apply. A Quick Guide explains the workflow separately from static About information. This document captures the implemented native interface; the Swift sources are authoritative for AppKit rendering and behavior.

**Key Characteristics:**
- Compact dark native popup with a single history list.
- Blue selection and right-aligned shortcuts for the first nine rows.
- Cached image thumbnails and one on-demand adjacent preview.
- System typography, contrast-aware text, and native menus and alerts.
- Native General, Storage, and Appearance toolbar tabs for persisted settings.

## Colors

The default palette uses a shared dark surface for history and preview, with one functional blue selection accent. Settings offers System, Light, and Dark appearances, a custom background color, and a configurable selection color. The frontmatter records defaults.

### Primary

- **Selection blue:** the default selected history row; it carries keyboard and pointer selection equally. The selection color well changes this accent.

### Neutral

- **History surface:** the main popup background.
- **Preview surface:** the adjacent preview background, sharing the history appearance and material settings.
- **Selected text and shortcuts:** the same fully opaque white or black ink, chosen for the stronger contrast against the configured selection color. The default blue uses white.
- Native backgrounds use AppKit `labelColor` for body and preview text, and `secondaryLabelColor` for unselected shortcuts, empty state, metadata, and footer hint. System appearance inherits macOS; Light uses `aqua`; the default Dark uses `darkAqua`.
- With a custom Solid background, both body and secondary text use fully opaque white or black, chosen for the stronger contrast against that background. The same rule applies when Reduce Transparency resolves a material to Solid. Material surfaces retain semantic native text colors.

Custom color wells store six-digit sRGB hex values. AppKit remains the rendering authority for colors and native controls.

## Typography

All interface text uses native system fonts through `NSFont`. The frontmatter's `system-ui` is its portable counterpart. The implementation leaves line heights and letter spacing to the native font system.

- **Body:** regular search text, row titles, and selectable preview text. Text size is configurable from 12 to 18 points in 1-point steps, defaulting to the frontmatter value.
- **Shortcut:** medium-weight, right-aligned row shortcuts, one point smaller than the configured body size.
- **Empty:** regular centered empty or no-results message.
- **Label:** regular Clear History… action and preview metadata.
- **Hint:** smaller secondary footer status.

Row titles truncate in the middle so path and URL endings remain useful. Footer messages truncate at the end. Preview metadata wraps to at most three lines. Settings uses native 13-point labels and semibold section headings, 12-point secondary help text, and monospaced digits for slider values. Storage uses 24-point medium monospaced digits for its primary metrics and 13-point monospaced digits for compression values.

## Layout

Measurements in the native implementation are logical points; the frontmatter uses portable pixel strings for the same numeric values.

The history panel defaults to the frontmatter width. Settings adjusts it from 420 to 720 points in 20-point steps. It is borderless and resizable, with a declared minimum size of 420 × 148 points. Empty history, no-results, and load-error states request a compact 148-point height. Populated results request a height equal to 90 points plus the row heights, with a 148-point floor. Both use a ceiling of the smaller of 640 points or the visible screen height minus 60 points. AppKit also applies the panel's size constraints. Resizing preserves the top edge.

The header is 28 points high, placed 10 points below the top, with a 14-point leading inset and 12-point trailing inset. It contains only the expanding search field and 24-point More control, separated by a 10-point gap. The list spans the popup width and starts 8 points below the header. It uses an overlay scrollbar that hides when unnecessary, with no table header or visible scroll border. The scroll area has a 56-point minimum height. A sibling stack outside the scroll view centers the empty/error message and optional recovery button in the list region, with 14-point horizontal padding, centered text, and an 8-point gap.

Text rows are 30 points tall. With Show image thumbnails enabled, image rows are 64 points tall and contain a proportionally downscaled thumbnail in a 150 × 52-point frame. Disabling thumbnails presents their titles at the text-row height. Titles and thumbnails begin 12 points from the row edge; the shortcut column is 44 points wide, inset 12 points from the right. Selection is inset 4 points horizontally and 1 point vertically.

The footer is 22 points high, with 14-point horizontal insets, a 9-point bottom inset, and 10-point gaps. A native separator sits above it; Clear History… is on the left and the flexible status is right-aligned. Newest and Older appear between them when paging is available or the user is on an older page.

The preview is 400 points wide with a 480-point minimum height to retain a vertical shape. Image previews fit the downscaled image and metadata; text previews match the parent history popup height when taller. Dimensions are capped to the visible screen minus 16 points. The preview aligns to the parent's top edge where space permits. It opens 8 points to the left of history, moves to the right when the left side does not fit, and clamps to the screen with an 8-point margin. Content has 16-point top and horizontal insets. An 8-point gap separates it from the separator; metadata has 8-point top and bottom insets and takes only the height its text needs, up to three lines. Images align to the top and scale proportionally down to fit the content area; their natural size cannot enlarge the window. This is a desktop window layout, with no web or mobile breakpoints.

Settings is a separate titled window with General, Storage, and Appearance toolbar tabs. Its nominal content size is 620 × 600 points. Each page scrolls vertically when needed. A flipped document stays at least as tall as the scroll viewport, with the content stack anchored 24 points below its top and inset 26 points horizontally; extra room stays below the content. All three pages use 12-point gaps between groups, with compact rows inside them. General and Appearance align a 132-point label column with a 330-point control column across a 16-point gap where a label/control row is needed. A compact, intrinsic-width Reset All Settings… button stays at the bottom left, outside the scroll area. Validation errors appear only on the page that caused them.

## Elevation & Depth

Both floating panels use AppKit's native window shadow (`hasShadow = true`). The default Solid surface is opaque. Frosted uses `NSVisualEffectView` with the native popover material behind the window. Liquid Glass uses an actual `NSGlassEffectView` on macOS 26 and later; earlier systems fall back to Frosted. A custom Frosted background adds a subtle color tint; Liquid Glass uses the native glass tint. AppKit owns the material and shadow rendering.

Opacity is adjustable from 65% to 100% in 5-point percentage steps and affects only the backdrop. Text, selection, thumbnails, and controls remain opaque. Reduce Transparency resolves either material to fully opaque Solid. Both panels share these appearance settings.

## Shapes

Both panels default to gently curved corners using the panel radius token. Settings adjusts their corner radius from 0 to 24 points in 1-point steps. The history surface clips its contents to those corners. The blue selection has its own smaller radius and inset, leaving the outer panel silhouette visible. Native search controls, menus, alerts, separators, and SF Symbols retain their AppKit shapes.

## Components

### Search and header

The global Open shortcut anchors the popup’s top-left corner at the pointer in AppKit global coordinates, choosing the screen under that pointer. The frame is clamped to the screen’s visible area with an 8-point margin. The first asynchronous result reuses that captured pointer anchor after sizing; later content changes preserve the top edge and clamp again to keep history on-screen.

The menu-bar icon opens history on a left click. Right-click or Control-click opens a native context menu with Open History, Settings, Pause/Resume Recording, Storage Info, Clear History…, Quick Guide…, About, and Quit. Opening the menu dismisses history and its preview. Clear History… opens a confirmation dialog; the recording title follows the current state in both menus. Paused recording uses a pause-circle menu-bar symbol and a tooltip directing the user to resume.

Search is an `NSSearchField` with the placeholder “Search…” and the accessibility label “Search clipboard history.” It receives focus and selects its existing text when history opens, so typing replaces the previous query. Its native focus ring is disabled. Typing and the native clear action reset pagination and start a 120-millisecond debounced search. Standard Edit menu actions, including ⌘A, remain available. Down Arrow moves focus to the first row; Return copies the selected result; Escape closes history.

The borderless More control uses the `ellipsis.circle` SF Symbol with the accessible name and tooltip “More options.” Its native menu contains Settings, newest and older page actions, delete, preview, pause/resume recording, storage information, Quick Guide…, About, and Quit. These actions are not a second navigation column. The standard Window → Close Window action uses ⌘W; closing a preview returns focus to history. An active confirmation remains in front when another app window is requested.

About uses the native macOS About panel with the bundled Mnevo icon centered above the app name, bundle version and build number, a brief description, and a clickable `kxrxh/mnevo` GitHub link. This is static app information; usage instructions stay in the Quick Guide and Settings. It dismisses history and its preview before opening and centers the window on screen.

### Quick Guide

Quick Guide… opens a separate 520 × 540-point native titled window from More, the menu-bar context menu, or Help. “Using Mnevo” leads five compact rows with monochrome SF Symbols, short instructions, and right-aligned keyboard shortcuts: copy as usual, open and find, copy a saved item, preview, and change settings. The instructions use the configured shortcuts, current hover delay, and recording state. They explain that file references point to the original files and that choosing an item copies it before the user pastes with ⌘V. Open Settings… provides a direct next action. Escape or ⌘W closes the guide; closing releases its controller. Opening the guide hides history and its preview.

### History rows

The single list selects its first result after loading and shows at most 50 items per page. The query checks for one extra item to determine whether Older is available without displaying an empty extra page at an exact page boundary. Pointer movement over a valid row selects that row. Text rows show a single title or the entry kind when the title is empty. Image rows substitute the thumbnail for the title, with a native photo symbol while the thumbnail is loading. Row accessibility labels include kind and title; the tooltip carries the full title.

A row click or Return copies the selected item, closes history, and returns to the previous application. The user then pastes with ⌘V. ⌘1–9 directly copies the matching visible row; the right-hand labels show “⌘ 1” through “⌘ 9”. Delete removes the selected entry by default; Settings can change or disable that shortcut. Local shortcut handling preserves ordinary search editing.

### Footer and states

Clear History… is a borderless text action that opens a native confirmation alert before deleting saved history. It is disabled for known-empty history and while copying or maintaining storage. Newest returns to the first page; Older advances only when another page exists. Both stay visible on an older page, with unavailable directions disabled, and are disabled while results are loading, copying, or storage is being updated. Selection actions are also disabled until a valid selection is ready.

The ordinary status is “Return to copy · ⌘V to paste.” The same area reports searching, copying, paused recording, an unavailable Open shortcut, and failed saves or copies. Empty history says “Copy text, an image or a file to start.” Paused empty history says “Recording is paused.” An empty filtered result says “No matching items.” If an older page becomes empty after history changes, “No older items.” and “Use Newest to go back” keep the recovery route visible.

A load error shows “Couldn’t load history.” with Try Again; the error detail is available in the footer tooltip. A query over 1,024 UTF-8 bytes shows “Search is too long.” with Clear Search and a shorter-search hint. Recovery keeps the same compact empty-state geometry. Dismissing history cancels a pending copy request so a delayed search cannot copy after the popup closes.

### Adjacent preview

Only one preview exists at a time. Hover preview is enabled by default. A still pointer over a row for the configured delay requests it; further movement before it opens restarts the timer. The default delay is 2 seconds, configurable from 1 to 5 seconds in 0.5-second steps, and hover preview can be disabled. Moving to another row immediately dismisses the old preview and requires a new stillness interval before showing that row. The configured Preview shortcut (Space by default), Right Arrow, or Preview Selected in More opens the selected preview immediately and focuses its text view, so long text can be scrolled and selected. Escape dismisses the preview and returns focus to history. Hiding history or changing results dismisses the preview.

Images scale proportionally down. Text is plain, read-only, selectable, and vertically scrollable, with a 4-point text-container inset. Metadata shows the kind, original and stored sizes, and available source or dimension details.

Thumbnail data is generated with a maximum dimension of 256 pixels and accepted only up to 128 KiB. Display preview images have a maximum dimension of 1024 pixels and are accepted only up to 4 MiB. Thumbnail caching is limited to 32 entries and 4 MiB of estimated decoded cost. Hiding history or deactivating Mnevo drops cached and cell-held thumbnails; generation checks reject late loads after hide/reopen, and detached reusable cells clear their image references. The preview is loaded on demand and its image/text content is released on dismissal; full clipboard payloads are not needed to draw history rows.

### Settings

Settings opens from More, the application menu, or ⌘,. Closing it releases its controller and controls. Reopening uses saved settings and discards an unapplied history-limit draft; an active storage operation keeps the recreated controls disabled until completion. Opening it hides history and its preview so the floating panels do not cover the controls. General, Storage, and Appearance are native `NSTabViewController` toolbar tabs with gear, internal-drive, and palette symbols; controls, focus, separators, and the selected-tab treatment follow AppKit.

General has compact Startup, Shortcuts, and Hover preview groups. Startup uses left-aligned native checkboxes for Show menu-bar icon, Open history at startup, and Launch at login. The first two choices persist with app preferences and default to enabled. Login-item state comes from macOS; pending approval uses a mixed checkbox state and explanatory text with an Open Login Items Settings… action. Status and approval controls appear only when needed. Failed changes show an inline error and preserve the latest system state. A short recovery note explains that reopening the running app from Finder opens Settings when its icon is hidden.

Open history, Preview, and Delete shortcuts default to ⇧⌘V, Space, and Delete respectively. Clicking a recorder shows “Type shortcut…”; the next supported key combination is recorded, Escape cancels, Tab leaves the recorder, and the adjacent clear control disables the action. Clear is disabled when no shortcut is set. Duplicate and reserved combinations display an inline error without replacing the saved settings. The global Open shortcut is suspended while recording, and an unavailable replacement retains the previous shortcut. A startup registration failure remains visible in General until resolved. Return, Escape, Tab, arrows, ⌘1–9, Settings (⌘,), Close (⌘W), and Quit (⌘Q) retain their navigation or application roles. “Preview after a pause” enables its delay slider, with a short note that pointer movement restarts the delay.

Storage leads with Disk space and Saved items. Disk space is the allocated database/journal/shared-memory footprint; its tooltip explains that previews and search data are included. A separate Compression group shows Before compression, After compression, and Saved for clipboard payloads. Saved shows the percentage and bytes saved, not disk space reclaimed. Refresh reloads the figures; Show in Finder reveals the database. Selecting Storage and new captures while it is visible also refresh usage. Labels and short notes replace explanatory paragraphs; compression remains automatic.

The Maximum items field accepts whole numbers from 0 to 1,000,000; 0 is the default Unlimited policy. Editing the field stages a draft, and Apply requests the change. If the current history exceeds the requested limit, a confirmation precedes pruning. The saved policy removes oldest entries first at startup and after captures. Unrelated General or Appearance changes preserve an unapplied draft.

Cleanup pairs Free Up Space with “Keeps all saved items” and Clear History… with “Deletes all saved items.” Free Up Space reclaims unused database and journal space; a blocked checkpoint reports an error rather than claiming reclamation succeeded. Clear History… uses the existing confirmation. Cleanup and limit changes run on the storage queue, show busy/error status, and disable Storage controls and every Reset All Settings… button until complete. Storage Info in the popup and menu-bar menus opens this tab.

Appearance starts with a 112-point-high live sample made from the shared native appearance surface. It shows a search line, one selected sample row with ⌘1, and a second sample title. It reflects theme, surface, colors, opacity, corners, text size, and contrasting ink without loading clipboard history. The sample fills the available settings width; the Popup width slider changes the actual history panel.

Theme and surface, Colors, and Layout group the controls. The background color well is enabled only when Custom color is selected. A short surface note appears for a Reduce Transparency override or a Liquid Glass fallback; other platform details stay in tooltips. Controls apply and save immediately, and the window follows the chosen native theme.

Reset All Settings… opens a native confirmation naming shortcuts, appearance, startup preferences, and the history limit. Reset Settings restores defaults, including the compact dark Solid appearance, enabled hover preview, and thumbnails. Saved history and the system Launch at login choice stay unchanged. Cancel preserves current settings. Reset and validation use the current page's error area rather than copying errors to other tabs.

The native Settings captures are [General](docs/settings-general.png), [Storage](docs/settings-storage.png), and [Appearance](docs/settings-appearance.png). Solid remains the default.

### Preview-mode isolation

The `--preview` demo uses an in-memory history database, a private clipboard, and the `dev.kxrxh.mnevo.preview` settings suite by default. Recording is off, so inspecting the interface does not capture the user's clipboard or touch the normal history directory. Explicit `MNEVO_DATA_DIR` or legacy `CLIPKEEP_DATA_DIR` overrides select a database directory, and `MNEVO_SETTINGS_SUITE` selects a settings suite; those overrides remain available for controlled inspection.

## Do's and Don'ts

### Do:
- Do preserve the compact dark Solid default, one history list, and native system typography.
- Do use the configured accent for the selected row and retain the visible ⌘1–9 shortcuts with fully opaque contrasting ink.
- Do keep previews adjacent, singular, and loaded on demand.
- Do retain semantic native colors or contrast-aware custom Solid ink, accessible names, keyboard actions, and confirmation for clearing history.
- Do keep Settings native, top-aligned, and persisted; use Apply for history limits.
- Do keep row thumbnails bounded and cached rather than decoding full clipboard images for the list.

### Don't:
- Don't replace the pinned compact popup with a dashboard, grid, or permanent inspector.
- Don't open pointer previews immediately; honor the configured stillness delay and hover toggle.
- Don't render a full-resolution clipboard image as a row thumbnail or display preview.
- Don't fade content when changing backdrop opacity or bypass Reduce Transparency.
- Don't imitate Liquid Glass with a custom gradient; use the native material and documented fallback.
- Don't add decorative color or custom font dependencies to this utility surface.

## Current screen references

- [History](docs/history.png)
- [Compact search result in light mode](docs/history-search.png)
- [Quick Guide](docs/quick-guide.png)
