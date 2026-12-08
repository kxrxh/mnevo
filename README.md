# Mnevo

A native macOS clipboard manager with a Rust storage core and a small AppKit interface. History lives on disk; opening the popup loads at most 50 short entries. No WebView, network service, or cloud account.

## Use

Move `Mnevo.app` to a permanent location such as `/Applications` or `~/Applications`, then open it. Mnevo runs from the menu bar. Click its icon or press **⌘⇧V**; the global shortcut opens history at the pointer.

- Type to search. Matches include all entered words and prefixes; punctuation separates words. The search field's clear button returns to the unfiltered list.
- Click an item, press Return, or use ⌘1–9 to copy it. Then use **⌘V in the destination app**.
- Press ↓ to browse results, then Space for an immediate preview. **More → Preview Selected** also opens it. Text previews support selection and scrolling; Escape returns to history.
- Hold the pointer still over a row for **2 seconds** for a hover preview. Movement restarts the delay. Images scale down in a narrow pane beside history.
- When more results exist, **Older** opens the next page; **Newest** returns to the first page. Paging stops at the last result rather than opening an empty page.
- **⌘W** closes the active history, preview, Settings, or Quick Guide window. Standard search editing shortcuts work, including ⌘A to select all.

Open **Quick Guide…** from More or the menu-bar context menu, or choose **Help → Mnevo Quick Guide**. **About Mnevo** separately shows the logo, app name, version, and GitHub link.

Right-click or Control-click the menu-bar icon for history, Settings, recording controls, Storage Info, Quick Guide, About, and Quit. **Pause Recording** changes the tray icon and shows a paused status in history; choose **Resume Recording** to capture again. **Clear History…** asks before deleting saved items.

If history cannot load, use **Try Again**. An overly long search offers **Clear Search**. A failed capture leaves a footer notice with hover details; a later successful capture clears it.

## Settings

Open Settings with **⌘,** or **More → Settings**. History and its preview close to keep the controls visible. General and Appearance changes apply immediately and persist; history limits use Apply. Validation errors stay on the page that needs attention.

- **General:** Startup, Shortcuts, and Hover Preview groups. Show or hide the menu-bar icon, choose startup behavior, configure Launch at login, record or disable Open/Preview/Delete shortcuts, and adjust hover delay. Open defaults to **⌘⇧V**; conflicting global shortcuts preserve the previous binding.
- **Storage:** disk space and saved-item totals, compression figures, history limit, Refresh, Show in Finder, Free Up Space, and Clear History.
- **Appearance:** a live sample for theme, colors, and surfaces, plus opacity, corners, popup width, text size, and image thumbnails. Text and controls stay opaque.

**Reset All Settings…** asks before restoring app preferences, including the history limit. Saved history and macOS Launch at login are unchanged.

Liquid Glass uses the native macOS 26+ effect; older systems use Frosted. Reduce Transparency switches effects to an opaque surface. When the menu-bar icon is hidden, use the Open shortcut or reopen Mnevo from Finder to open Settings. Launch at login uses macOS Login Items; pending approval appears in Settings with a link to the system controls. Keep the app in a permanent location before enabling it.

The supplied build is for Apple silicon, targeting macOS 13+. It was tested on macOS 27.2.1; macOS 13–26 and Intel hardware have not been exercised.

## Storage and limits

Text, RTF, HTML, PNG/TIFF/JPEG/HEIC/GIF images, PDF payloads, and file URLs are retained. Original rich text and image bytes are restored. When a rich-text item supplies no plain text, readable text is derived from RTF/HTML inputs up to 256 KiB and capped at 64 KiB for identification and search; the original rich format stays intact. Existing plain text is fully indexed.

File URLs refer to the original files; the files themselves are not backed up. If PNG and TIFF representations of the same image are both offered, PNG is retained. Thumbnails are capped at 256 pixels, larger previews at 1024 pixels. Text previews contain at most the first 64 KiB. Only one larger preview is held; its content is released on dismissal. The thumbnail cache has a 4 MiB cost limit and is cleared when history hides or Mnevo deactivates. Closing Settings releases its controller; saved preferences are restored on reopening, while an unapplied history-limit draft is discarded.

Large payloads use incremental SQLite reads and writes to avoid extra full-size BLOB copies. Payloads and text previews use fast Zstandard level 1 compression. Already compressed image formats bypass recompression, and payload compression is kept only when it saves space. SQLite uses a 2 MiB page-cache target, disabled memory mapping, and a position-free FTS5 index. Earlier prototype search indexes are upgraded transactionally without changing original payloads.

Captures are limited to 64 MiB per representation, 128 MiB total, and 256 pasteboard items. Very large clipboard data can still cause temporary memory spikes while macOS hands it to the app or it is restored. The clipboard APIs do not provide a hard process-memory ceiling. The history item limit defaults to **0 (Unlimited)**. Storage accepts whole-number limits from 0 to 1,000,000; press Apply to save one. If existing history exceeds the new limit, confirmation appears before older entries are removed. The saved limit is enforced oldest-first at startup and after new captures.

Storage usage counts allocated space for the database, journal, and shared-memory files. Original/stored content and savings describe the clipboard payloads; disk usage also includes previews, search data, and other database overhead. Usage refreshes when Storage is selected and after new captures while that tab is visible. Compression remains automatic.

Deleted entries free space for later history. **Free Up Space** returns unused database and journal space to disk while preserving the remaining history. If another reader blocks reclamation, it reports an error so you can retry. Maintenance runs on the storage queue; Storage controls and Reset All Settings… are disabled while it runs. **Clear History…** keeps its confirmation dialog. **Storage Info** in either menu opens this tab.

Normal storage: `~/Library/Application Support/Mnevo/history.sqlite`, in a private directory. It is local and unencrypted. Concealed, transient, autogenerated and known password-manager markers are ignored; ordinary copied secrets without these markers can still be recorded. Deleting entries is not secure erasure; SQLite can retain/reuse freed disk pages.

On first launch, an existing Clipkeep prototype history directory is renamed to Mnevo if the new directory does not yet exist. A custom data-directory override bypasses this migration.

## Measured performance

Measured on this Apple silicon Mac on 8 December 2026 using the release storage benchmark, 100,000 synthetic text entries, and compressed text previews. The fixture deliberately repeats text and is highly compressible; it is not an estimate for screenshots or diverse real-world history.

| Measurement | Result |
| --- | ---: |
| Raw original payloads | 1,621,288,890 bytes |
| Compressed original payloads | 9,858,150 bytes |
| Complete database, including previews/index | 46,706,688 bytes |
| Bulk import | 20.97 seconds |
| Storage process peak physical footprint, import + queries | 8,044,928 bytes |
| Storage process peak RSS | 9,994,240 bytes |
| Newest 50 entries, median | 0.013 ms |
| Common-word search matching every entry, median | 24.791 ms |
| Multiword search `Entry 12345`, median | 4.956 ms |
| No-match search, median | 0.024 ms |

Search medians cover 20 calls and exclude the UI's 120 ms typing debounce. A separate prototype app run with this history plus five demo items measured **26.5 MiB physical footprint**, **27.3 MiB peak**, and about **88.7 MiB RSS**. Physical footprint and RSS are different macOS metrics. That native run used the Solid surface and browsed the list with recording disabled. These measurements predate the Settings window and do not measure sustained real clipboard capture, large-image peaks, Frosted, or Liquid Glass. Optional effects can use additional resources.

The later [memory audit](docs/MEMORY_AUDIT.md) measures the current optimization patch against its baseline: storage peaks for a 64 MiB incompressible payload fell from 260.4 to 132.3 MiB on save and 129.7 to 65.6 MiB on read. The native pasteboard stress probe improved less, and a large text-indexing peak remains; the audit separates these cases and includes raw results.

## Build and verify

Requires Rust/Cargo and Apple's Swift/command-line tools.

```sh
./scripts/build.sh
./scripts/test.sh
```

Build artifacts default to `.build/`; set `CLIPKEEP_BUILD_DIR` to put them elsewhere. By default, the app is locally ad-hoc signed and not notarized. Third-party license texts are included in the source and app bundle.

Create a versioned local ZIP and SHA-256 checksum with `MNEVO_SIGNING_IDENTITY=- ./scripts/package.sh`. Packages default to `.build/packages/`. See [RELEASING.md](RELEASING.md) for installation checks and the explicit Developer ID signing/notarization workflow required for a public macOS download. The package command does not publish to GitHub.

For UI demonstrations, launch with `--preview`. By default it uses an in-memory database, a private clipboard, and the separate `dev.kxrxh.mnevo.preview` preference suite, with recording off. Explicit `MNEVO_DATA_DIR` and `MNEVO_SETTINGS_SUITE` overrides still select their specified locations. Quit preview mode and open the app normally to record the real clipboard; preview mode cannot change Launch at login.

Native checks use a uniquely named temporary pasteboard and isolated preferences, never the normal clipboard. They also register and release temporary modified F19/F20 shortcuts to verify conflict handling. A restrictive command sandbox can block those macOS services.

Verification passed with 34 Rust tests, Clippy with warnings denied, rustfmt, and 30 native checks covering clipboard restoration, privacy markers, previews, persistence, search/copy races, dwell timing, settings recovery, shortcuts, appearance, migration, layout, Startup controls, hidden-icon recovery, pointer placement through asynchronous resizing, Storage controls, retention, compaction, large-blob bounds and rollback, hidden-thumbnail cleanup, stale-load races, Settings release, and busy-state recovery after reopening. Login-control tests cover errors and pending approval through supplied callbacks. An isolated ad-hoc-signed test app successfully registered a native login item and then unregistered it; Mnevo's own login preference was not changed. Visual inspection verified all three Settings tabs, populated Storage usage, its Unlimited default, Refresh, and maintenance controls. The automated preview focus assertion was skipped when macOS declined test-app activation; interactive checks verified preview focus, Escape dismissal, ⌘A, ⌘W, search clearing while browsing, paging, the guide, and light/Dark appearance with Solid and Liquid Glass. A logout/login cycle, VoiceOver, and pasting into destination apps were not exercised.

Reproduce the storage benchmark with a fresh destination path:

```sh
CARGO_TARGET_DIR=.build/target cargo run --locked --release --manifest-path core/Cargo.toml --example benchmark -- /tmp/clipkeep-benchmark.sqlite 100000
```

## Source

- `core/`: compressed payloads, bounded metadata queries, indexed search, deduplication, transactions, and the C bridge.
- `native/`: clipboard access, compact AppKit popup, thumbnail/preview generation, and native integration checks.
- `scripts/`: local build and verification.
- `DESIGN.md`: native interface values and interaction rules.
