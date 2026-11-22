# Folio

A free, local-first sketchbook for iPhone, iPad, and Mac. Create a notebook, choose a cover and paper, and write with a keyboard, Apple Pencil, finger, or mouse. The app has no account requirement, purchases, or notebook quotas.

## Screenshots

The sample *Botanical studies* notebook shows how Folio adapts from an iPhone to a wider window. Shelf tabs fit across a phone. iPad and Mac have room for a sidebar and page thumbnails. The mobile images are Xcode simulator captures, and the Mac images show the native app window. Select a screenshot for the full-size image.

| iPhone 18 Pro | 11-inch iPad Pro | MacBook Air |
| :---: | :---: | :---: |
| [<img src="docs/screenshots/iphone-shelf.png" width="160" alt="iPhone bookshelf with illustrated spiral covers and a paper tray">](docs/screenshots/iphone-shelf.png) | [<img src="docs/screenshots/ipad-editor.png" width="240" alt="iPad editor with a floating tool pill above a willow sketch">](docs/screenshots/ipad-editor.png) | [<img src="docs/screenshots/mac-editor.png" width="340" alt="Mac notebook window with a floating tool pill and a dotted drawing page">](docs/screenshots/mac-editor.png) |
| [View iPhone editor](docs/screenshots/iphone-editor.png) | [View iPad shelf](docs/screenshots/ipad-shelf.png) | [View Mac shelf](docs/screenshots/mac-shelf.png) |

The text tool places the cursor beside the sketch to type “leaf tip.” [Typing on iPhone](docs/screenshots/iphone-inline-text.png) · [Typing on iPad](docs/screenshots/ipad-inline-text.png)

## Run

Open `Folio.xcodeproj` in Xcode, select the **Folio** scheme, choose **My Mac** or an iPhone or iPad simulator, and press **⌘R**. Use **⌘U** to run the tests. For a personal iPhone or iPad, choose your development team in the Folio target’s **Signing & Capabilities** settings before running. Development used Xcode 27.2. Deployment targets are iOS/iPadOS 17 and macOS 14.

## The notebook

- Choose **New** on iPhone or **New notebook** in a wide window. Pick an illustrated cover and paper, or start from a paper sample in the **Paper tray**.
- Use **Bookshelf** to search or sort your notebooks. **Linked PDFs** shows documents that save back to their original files. Long-press or secondary-click a cover to rename or delete a notebook.
- Select the pen, highlighter, or stroke eraser to mark a page. Choose the ink swatch for pen width and color. Undo and redo apply to the current page during editing.
- Choose the **Text** tool, then tap or click where you want to type. Tap existing text to edit it. Each block saves as you type. **Done** dismisses the caret. Use **Add page** for a new sheet.
- Select the hand to pan. Page settings offer zoom levels. A page rail appears in wider windows, and the bottom controls work in compact layouts.
- Choose **Open PDF → Import a copy** on the shelf for a local working copy. Export from the editor to create a PDF with the visible pages, text, and marks. The original notebook keeps its editable strokes. PDF exports are for reading and sharing; interactive forms and links are not preserved.
- Notebooks save on the current device. For automatic write-back, open a linked PDF as described below.

## Write with Apple Pencil on iPad

Choose **Pen** in the floating tool pill. Light pressure makes a fine line and firmer pressure makes a thicker one. Short strokes and dots work for punctuation. The highlighter keeps an even width. The pill uses Liquid Glass on iPadOS 26 and later and switches to an opaque paper surface when Reduce Transparency is on.

- **Double tap** the side of Apple Pencil Pro or Apple Pencil (2nd generation). Choose **Switch Between Current Tool and Eraser** in iPad Settings to erase a stroke and double tap back to your writing tool.
- **Squeeze** Apple Pencil Pro with **Show Tool Palette** selected. Choose a tool, ink color, or pen width. When the Pencil tip is hovering over the canvas, Folio places the palette near it.
- Change either gesture in **Settings → Apple Pencil**. Folio also supports the previous-tool, color-palette, and ink-attributes actions where iPadOS offers them. Turn on **Only Draw with Apple Pencil** there to keep fingers from making ink marks. [Apple Pencil settings](https://support.apple.com/guide/ipad/ipadc55b6c7a/ipados)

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

The Xcode UI suite switches tools in the pill, types in two places, draws a stroke, checks undo and redo, adds a page, and reopens the notebook. It also checks paper selection and the Mac file picker. Unit tests exercise Pencil gesture preferences, pressure changes, old notebooks, and the widths and positions of ink paths in a reopened linked PDF. The development build was installed and launched on an iPad Air over USB. Pencil feel and physical barrel gestures still need a hands-on check.

A Drive for desktop integration check created a disposable PDF, wrote text at a selected page coordinate, reopened the notebook, and updated it again. Both automatic saves retained the same Drive file-provider item identifier. The check read the annotation back from the linked PDF and verified its text and bounds. Live upload from a signed-in iPhone or iPad has not been verified.
