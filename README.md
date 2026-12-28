<img src="docs/images/banner.webp" width="1280" alt="Mnevo — Clipboard history for macOS">

Press **⌘⇧V** to open clipboard history at your pointer. Type to search or use **↑** and **↓** to browse. Press **Return** to copy a result, then paste with **⌘V**.

[Download Mnevo](https://github.com/kxrxh/mnevo/releases/latest) · Apple Silicon · macOS 13 or later

<img src="docs/images/history.png" width="520" alt="Mnevo history with a search field and numbered results">

## Install

Open the DMG and drag **Mnevo** into **Applications**. The app is signed with Mnevo’s own certificate and hasn’t been notarized by Apple. You don’t need Xcode or a certificate. On first launch, macOS may ask you to approve it in **System Settings → Privacy & Security**.

For updates, choose **More → Help & Updates → Check for Updates**. Mnevo verifies the download and the app’s signature before installing the update.

**Updating from 0.3.10 or earlier?** If automatic paste needs approval again, click **Open Accessibility** in General. Remove the old Mnevo entry with **−**, then drag the app selected in Finder into the list and enable it. Mnevo will restart. New releases use the same signing identity so this should be a one-time step.

## Using history

- The first result is already selected. Press **↓** once to reach the second. You can start typing at any time to search.
- Click an item, press **Return** or use **⌘1–9** to copy a numbered item.
- To paste directly into the previous app, turn on **Settings → General → Paste automatically on selection**. Allow Mnevo in **System Settings → Privacy & Security → Accessibility**. Mnevo restarts once after approval. If you grant access later, choose **Restart Mnevo** in General. Browsing and hovering never paste.
- Hover over an item to preview it. Change the delay or turn previews off in **Settings → General**.
- Right-click an item to pin it to the top. Giving it a snippet name also pins it.
- Right-click the menu-bar icon and choose **Pause Recording** to stop saving new copies.

## Storage

Mnevo saves text, images and file references in an **unencrypted database on your Mac**. File entries point to the original files.

In **Settings → Storage**, choose how long to keep history, how many items to save, or how much space they can use. Combine any of the three. Mnevo removes the oldest unpinned items first. Pins are exempt and survive **Clear History**.

The size limit counts stored clips, thumbnails and previews. The database also uses space for search and may keep freed space for reuse. Choose **Free Up Space** to reclaim it.

[Build and test Mnevo](docs/BUILDING.md) · [MIT license](LICENSE)
