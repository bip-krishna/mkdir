# Folio

A free, local-first sketchbook for iPhone, iPad, and Mac. Create a notebook, choose a cover and paper, and write with a keyboard, Apple Pencil, finger, or mouse. The app has no account requirement, purchases, or notebook quotas.

## Screenshots

The sample *Botanical studies* notebook shows how the drawing page adapts to each screen. The iPhone and iPad captures are from Xcode simulators. The Mac captures show the native app window. Select any image to view it at full resolution.

| iPhone 18 Pro | 11-inch iPad Pro | MacBook Air |
| :---: | :---: | :---: |
| [<img src="docs/screenshots/iphone-shelf.png" width="160" alt="Two-column notebook shelf on iPhone">](docs/screenshots/iphone-shelf.png) | [<img src="docs/screenshots/ipad-editor.png" width="240" alt="iPad page editor with a willow sketch and three page thumbnails">](docs/screenshots/ipad-editor.png) | [<img src="docs/screenshots/mac-editor.png" width="340" alt="Mac notebook window with a dark toolbar and a dotted drawing page">](docs/screenshots/mac-editor.png) |
| [View iPhone editor](docs/screenshots/iphone-editor.png) | [View iPad shelf](docs/screenshots/ipad-shelf.png) | [View Mac shelf](docs/screenshots/mac-shelf.png) |

The field studies notebook shows the text cursor at the second of two tapped positions. [Typing on iPhone](docs/screenshots/iphone-inline-text.png) · [Typing on iPad](docs/screenshots/ipad-inline-text.png)

## Run

Open `Folio.xcodeproj` in Xcode, select the **Folio** scheme, choose **My Mac** or an iPhone or iPad simulator, and press **⌘R**. Use **⌘U** to run the tests. For a personal iPhone or iPad, choose your development team in the Folio target’s **Signing & Capabilities** settings before running. Development used Xcode 27.2. Deployment targets are iOS/iPadOS 17 and macOS 14.

## The notebook

- Use **+** on the shelf to start a notebook. Choose plain, ruled, grid, or dot paper. Long-press or secondary-click a cover to rename or delete a notebook.
- Select the pen, highlighter, or stroke eraser to mark a page. Choose the ink swatch for pen width and color. Undo and redo apply to the current page during editing.
- Choose the **Text** tool, then tap or click where you want to type. Tap existing text to edit it. Each block saves as you type. **Done** dismisses the caret. Use **Add page** for a new sheet.
- Select the hand to pan. Page settings offer zoom levels. A page rail appears in wider windows, and the bottom controls work in compact layouts.
- Choose **Open PDF → Import a copy** on the shelf for a local working copy. Export from the editor to create a PDF with the visible pages, text, and marks. The original notebook keeps its editable strokes. PDF exports are for reading and sharing; interactive forms and links are not preserved.
- Notebooks save on the current device. For automatic write-back, open a linked PDF as described below.

## Automatically save edits to Google Drive

1. On iPhone or iPad, sign in to the Google Drive app and enable **Drive** under **Files → Browse → More → Edit**. On Mac, sign in to **Google Drive for desktop** so Google Drive appears in Finder. [Apple’s Files setup](https://support.apple.com/en-us/102238) · [Drive for desktop on macOS](https://support.google.com/drive/answer/12178485)
2. In Folio’s notebook shelf, open the PDF menu beside **+** and choose **Link PDF for auto-save…**. Select an editable PDF in your Google Drive location.
3. Mark up the page or type directly on it. Folio groups changes for about two seconds and writes back to the selected PDF. **Saved to linked PDF** means the file provider accepted the write. Google Drive handles the upload and its timing.
4. Use **Sync** in the editor to save immediately, pause automatic saves, reconnect file access, or unlink. Reopen the notebook from the shelf to continue editing. Unlinking keeps the editable notebook on this device.

Folio keeps the original PDF and editable notes locally. Pending saves survive relaunch, and temporary write failures retry while the app can run. When the provider reports different file contents, Folio preserves both versions and stops writing. Export a copy to keep your edits separately. To work from the latest Drive version, unlink the old notebook and open the changed PDF as a new linked notebook. This workflow does not merge simultaneous edits across devices.

Linked saves add PDF annotations to the existing document and retain a private original so undo can remove previously synced marks. Encrypted PDFs and PDFs with signature restrictions are available only through the copy workflow when their permissions allow it. Existing copy-only notebooks stay local. To start syncing one of those PDFs, open its Drive original with **Link PDF for auto-save…**. The earlier notebook keeps its edits.

## Keyboard shortcuts

| Action | Shortcut |
| --- | --- |
| Create notebook | ⇧⌘N |
| Import PDF | ⇧⌘I |
| Add page | ⌥⌘N |
| Export PDF | ⇧⌘E |
| Undo or redo page edit | ⌘Z or ⇧⌘Z |

## Verification

Xcode tests on an iPhone 18 Pro simulator and an 11-inch iPad Pro simulator create a notebook, type in two places, draw a stroke, undo and redo, add a page, and reopen the notebook to check both text and ink. Mac tests cover the native text view accepting keyboard input, PDF text placement, conflict detection, and recovery after a pending save. Physical Apple Pencil behavior still needs a device test.

A Drive for desktop integration check created a disposable PDF, wrote text at a selected page coordinate, reopened the notebook, and updated it again. Both automatic saves retained the same Drive file-provider item identifier. The check read the annotation back from the linked PDF and verified its text and bounds. Live upload from a signed-in iPhone or iPad has not been verified.
