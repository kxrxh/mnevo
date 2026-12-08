# Memory audit — 8 December 2026

Large-payload storage peaks are about 49% lower. The native capture/save stress probe improved about 24%; macOS clipboard handoff still dominates the largest restore peak. Clipboard formats, compression choices, original bytes, and full-text search are preserved.

## Measured results

Peak **physical footprint**, in MiB (1 MiB = 1,048,576 bytes). These are separate release processes on the same Apple silicon Mac running macOS 27.2.1, before and after this patch. The baseline is commit `9c164dc`. Each scenario was measured once, so small differences are not meaningful.

| Workload | Before | After |
| --- | ---: | ---: |
| Storage: save 64 MiB incompressible payload | 260.4 | 132.3 |
| Storage: read that payload | 129.7 | 65.6 |
| Storage: save 64 MiB repetitive rich-text payload | 65.8 | 65.8 |
| Storage: read that compressed payload | 65.6 | 65.7 |
| Fully index 64 MiB repetitive plain text | 194.0 | 193.9 |
| Search a 100,005-item history in the core process | 6.7 | 6.9 |
| Native temporary-pasteboard capture/save, including fixture producer | 265.6 | 201.3 |
| Native temporary-pasteboard restore handoff | 198.5 | 198.5 |

The incompressible fixture is deterministic random data labeled `com.adobe.pdf`, not a real PDF. The repetitive fixture is text labeled `public.rtf`. Both are 64 MiB. Repetitive data occupies exactly 6,217 stored bytes before and after; incompressible data remains 67,108,864 bytes. All read runs verified the original bytes. The new reader also restored both old-format fixture databases.

The native probe runs the actual capture, Swift/Rust bridge, and clipboard restore functions on a uniquely named pasteboard. Its save case also owns the synthetic clipboard producer in the same process, so it is a stress probe, not a prediction of ordinary app memory. No normal clipboard contents or history database were used for these fixtures. Physical footprint is distinct from RSS, and these figures do not include the pasteboard server or other applications.

A separate native lifetime probe seeded 12 thumbnail images and opened/closed Settings. Footprint after Settings closed changed from 32.4 to 30.1 MiB. Cache entries now disappear on hide, and the Settings controller is deallocated on close. This does not imply all AppKit caches are returned to the OS.

Image capture already downsamples. An isolated 8192 × 8192 PNG fixture peaked at 47.3 MiB; that path was left unchanged. Search still loads at most 50 metadata rows. On the 100,005-item fixture, newest-page query medians were 0.011 ms before and 0.012 ms after; a common-word search was about 20.4 ms in both builds.

## Changes

1. **Avoid full SQLite BLOB copies.** Stored payloads of at least 1 MiB use incremental writes. Large reads go straight into the final output buffer; compressed reads stream through a bounded decoder. Size and codec validation happens before fetching payload bytes. Small payloads retain the simpler path.
2. **Release compression scratch earlier.** Discarded output is freed before raw insertion. Accepted compressed output is freed before text indexing. Compression level and the minimum saving threshold are unchanged.
3. **Drop hidden thumbnail ownership.** Hiding or deactivating history clears its cache and cell images. Detached reusable cells release images. Generation checks prevent late callbacks from refilling a hidden cache or cancelling a new request after reopening.
4. **Release closed Settings.** Closing the window releases its controller and controls. Saved preferences survive; an unapplied item-limit draft is discarded. Reopening during maintenance restores disabled controls until the operation finishes.

## Remaining costs

- Full-text indexing of a single 64 MiB text representation still peaks around 194 MiB. The full text remains searchable; it was not silently truncated to lower memory use.
- macOS pasteboard serialization and caching still produce a large restore peak. Sequential item preparation, a short-lived named-pasteboard wrapper, and allocator pressure relief did not reduce it in the isolated probe, so those changes were not shipped.
- Capture still accepts up to 64 MiB per representation and 128 MiB per clip. Pasteboard data must be fetched before its size can be checked. A provider may materialize an oversized representation before Mnevo can reject it. These limits are not a hard process-memory ceiling.
- Frosted/Liquid Glass, images, fonts, and AppKit controls carry native framework costs. Appearance preferences were preserved. This audit did not impose a smaller clipboard limit or replace native UI features.

## Reproduce the storage measurements

Use fresh paths. The benchmark refuses to overwrite an existing database and validates fixture identity before reading. Run save and read in separate processes.

```sh
CARGO_TARGET_DIR=.build/target cargo build --locked --release --manifest-path core/Cargo.toml --example memory_benchmark
/usr/bin/time -l .build/target/release/examples/memory_benchmark save /tmp/mnevo-memory-random.sqlite random com.adobe.pdf
/usr/bin/time -l .build/target/release/examples/memory_benchmark read /tmp/mnevo-memory-random.sqlite random com.adobe.pdf
```

Use `repeat public.rtf` or `repeat public.utf8-plain-text` with a different fresh path for the other cases. `/usr/bin/time -l` reports peak physical footprint and peak RSS on this macOS version. Raw measurements are in [memory-results.json](memory-results.json).

## Verification

31 Rust tests, Clippy with warnings denied, formatting, the release build, and 27 native checks passed. Native checks cover large raw/compressed round trips, compression preservation, abort rollback, corrupt payload bounds, hide/deactivate cleanup, late callbacks and immediate reopen, reusable cells, Settings deallocation, saved preferences, and busy-state recovery. One preview focus assertion was skipped because macOS declined activation of the command-launched test app.

Interactive inspection confirmed history thumbnails reload after closing/reopening, Settings rebuilds, and saved shortcut/hover/Storage preferences remain intact. Full-size destination-app pastes, a prolonged mixed-format capture soak, and arbitrary corrupt-database inputs were not comprehensively profiled.
