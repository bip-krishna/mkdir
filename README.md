# Folio

A free, local-first sketchbook for iPhone, iPad, and Mac. Create a notebook, choose a cover and paper, and write with a keyboard, Apple Pencil, finger, or mouse. The app has no account requirement, purchases, or notebook quotas.

## Run

Open `Folio.xcodeproj` in Xcode, select the **Folio** scheme, choose **My Mac** or an iPhone or iPad simulator, and press **⌘R**. Use **⌘U** to run the tests. For a personal iPhone or iPad, choose your development team in the Folio target’s **Signing & Capabilities** settings before running. Development used Xcode 27.2. Deployment targets are iOS/iPadOS 17 and macOS 14.

## The notebook

- Use **+** on the shelf to start a notebook. Choose plain, ruled, grid, or dot paper. Long-press or secondary-click a cover to rename or delete a notebook.
- Select the pen, highlighter, or stroke eraser to mark a page. Choose the ink swatch for pen width and color. Undo and redo apply to the current page during editing.
- Choose **Edit page text** to enter text. **Done** applies it to the page. Use **Add page** for a new sheet.
- Select the hand to pan. Page settings offer zoom levels. A page rail appears in wider windows, and the bottom controls work in compact layouts.
- Import a PDF from the shelf. Folio keeps a local working copy. Export from the editor to create a PDF with the visible pages, text, and marks. The original notebook keeps its editable strokes. PDF exports are for reading and sharing; interactive forms and links are not preserved.
- Notebooks save on the current device. The system file picker supports installed storage providers. Import and export are explicit file operations. Automatic Google Drive write-back is outside this version.

## Keyboard shortcuts

| Action | Shortcut |
| --- | --- |
| Create notebook | ⇧⌘N |
| Import PDF | ⇧⌘I |
| Add page | ⌥⌘N |
| Export PDF | ⇧⌘E |
| Undo or redo page edit | ⌘Z or ⇧⌘Z |

## Verification

The library, editor, and PDF stages were built and tested incrementally with Xcode. The final suite ran on an iPhone 18 Pro simulator, an 11-inch iPad Pro simulator, and an Apple silicon Mac. The interface test creates a notebook, enters text, draws a stroke, checks undo and redo, adds a page, relaunches, and checks both text and ink. Physical Apple Pencil behavior still needs a device test.
