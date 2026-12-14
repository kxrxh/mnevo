<img src="docs/images/banner.webp" width="1280" alt="Mnevo — clipboard history for macOS">

A small clipboard history app for macOS. Find something you copied a minute ago—or last week.

<img src="docs/images/history.png" width="520" alt="Mnevo clipboard history">

- Keeps text, formatting, images and file references.
- Searches your history as you type.
- Keeps pinned clips and named snippets at the top.
- Stores history on disk with fast compression and loads previews when needed.
- Lets you change shortcuts, colors, transparency and glass effects.

## Use it

Press **⌘⇧V** to open history at your pointer. Type to find an item, then press **Return** to copy it. Paste with **⌘V** in the app you’re using.

Hold still over an item for a preview, or press **Space** when search is empty. While searching, press **↓** to browse results, then **Space** to preview. Open settings with **⌘,**. The menu-bar icon also has a right-click menu.

Right-click an item to pin it or give it a name. Naming also pins it. Pinned items survive history cleanup; you can still delete them individually.

Choose **Check for Updates…** from More or the menu-bar menu. **Update Mnevo** downloads and verifies the installer directly from GitHub. Choose **Restart Mnevo** when you’re ready. Your history and preferences stay in place.

<img src="docs/images/settings.png" width="520" alt="Appearance settings with a live preview">

## Install

Mnevo needs **Apple Silicon and macOS 13 or later**. Download the DMG from [Releases](https://github.com/kxrxh/mnevo/releases/latest) and drag **Mnevo** into **Applications**. Open it from there. You can enable **Launch at login** in Settings.

If you’re upgrading from 0.3.4 or 0.3.5, quit Mnevo and replace the app using the DMG once. Version 0.3.6 and later update directly from GitHub.

Mnevo is ad-hoc signed and not notarized. On first launch, macOS may require approval in **System Settings > Privacy & Security**.

To make your own installer, follow the [build instructions](docs/BUILDING.md).

History stays on your Mac and is unencrypted. File entries point to the original files.

## Development

Swift/AppKit interface, Rust storage. [Build, test and package Mnevo](docs/BUILDING.md).

[MIT](LICENSE)
