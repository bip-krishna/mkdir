# Folio

A free, local-first sketchbook for iPhone, iPad, and Mac. Create a notebook, choose a cover and paper, and write with a keyboard, Apple Pencil, finger, or mouse. The app has no account requirement, purchases, or notebook quotas.

## Screenshots

The sample *Botanical studies* notebook shows how Folio adapts from an iPhone to a wider window. Shelf tabs fit across a phone. iPad and Mac have room for a sidebar and page thumbnails. The mobile images are Xcode simulator captures, and the Mac images show the native app window. Select a screenshot for the full-size image.

| iPhone 18 Pro | 11-inch iPad Pro | MacBook Air |
| :---: | :---: | :---: |
| [<img src="docs/screenshots/iphone-shelf.png" width="160" alt="iPhone bookshelf with illustrated spiral covers and a paper tray">](docs/screenshots/iphone-shelf.png) | [<img src="docs/screenshots/ipad-editor.png" width="240" alt="iPad editor with a floating tool pill above a willow sketch">](docs/screenshots/ipad-editor.png) | [<img src="docs/screenshots/mac-editor.png" width="340" alt="Mac notebook window with a floating tool pill and a dotted drawing page">](docs/screenshots/mac-editor.png) |
| [View iPhone editor](docs/screenshots/iphone-editor.png) | [View iPad shelf](docs/screenshots/ipad-shelf.png) | [View Mac shelf](docs/screenshots/mac-shelf.png) |

The text tool places the cursor beside the sketch to type “leaf tip.” [Typing on iPhone](docs/screenshots/iphone-inline-text.png) · [Typing on iPad](docs/screenshots/ipad-inline-text.png)

The *Ink studies* notebook shows the same sample path in cobalt Monoline, white Pen, and rose Fountain on Midnight dots. Each curve uses the same changes in pressure so you can compare the tips. [Compare the three pen tips on iPad](docs/screenshots/ipad-handwriting.png) · [See the brush controls](docs/screenshots/ipad-brush-options.png)

## Downloads and releases

Versioned builds are available on GitHub. The universal Mac DMG targets macOS 14 or later. The simulator ZIP runs on Apple silicon in an iPad or iPhone Simulator. The unsigned device IPA requires developer signing before it can run on physical hardware. For a personal iPad, the simplest route is to download the release source and run Folio from Xcode with your development team selected. [Folio releases](https://github.com/bip-krishna/mkdir/releases) · [Apple’s device distribution guide](https://developer.apple.com/documentation/xcode/distributing-your-app-to-registered-devices)

The Mac package is a development preview with an ad-hoc signature. Gatekeeper may block it after download. Developer ID signing and notarization are required for normal distribution outside the Mac App Store. [Apple’s notarization guide](https://developer.apple.com/documentation/security/notarizing-macos-software-before-distribution)

To run the simulator package, unzip it, boot an iPad or iPhone in Xcode Simulator, and run these commands from the directory containing `Folio.app`.

```sh
xcrun simctl install booted Folio.app
xcrun simctl launch booted studio.folio.notes
```

### Publishing a version

Push a new tag such as `v1.0.1` or `v1.0.1-beta.1`. The **Folio release** workflow runs Xcode unit tests, builds the three assets, and publishes them with checksums. Tags with a suffix are marked as prereleases. The repository variable `FOLIO_DRIVE_CLIENT_ID` supplies the public Google OAuth client identifier for those builds. Google’s configured audience controls who can sign in.

```sh
git tag -a v1.0.1-beta.1 -m "Folio v1.0.1 beta 1"
git push origin v1.0.1-beta.1
```

To build the same assets locally with Xcode, run `bash tools/package-release.sh v1.0.1-beta.1 build/release` from a clean checkout. Set `FOLIO_RELEASE_DRIVE_CLIENT_ID` when building with a configured OAuth client.

## Run

Open `Folio.xcodeproj` in Xcode, select the **Folio** scheme, choose **My Mac** or an iPhone or iPad simulator, and press **⌘R**. Use **⌘U** to run the tests. For a personal iPhone or iPad, choose your development team in the Folio target’s **Signing & Capabilities** settings before running. Development used Xcode 27.2. Deployment targets are iOS/iPadOS 17 and macOS 14.

## The notebook

- Choose **New** on iPhone or **New notebook** in a wide window. Pick an illustrated cover and paper, or start from a paper sample in the **Paper tray**.
- Use **Bookshelf** to search or sort your notebooks. **Linked PDFs** shows documents that save back to their original files. Long-press or secondary-click a cover to rename or delete a notebook.
- Tap the active **Pen** or **Highlight** tool to open its options. The swatch in the toolbar shows its current ink and width. iPad and Mac also keep favorite colors and three widths on screen while you write.
- Choose **Lasso** and circle handwriting, or tap a single stroke. Drag the selection to move it, or choose **Delete**. Undo and redo cover ink, selections, and typed edits on the current page.
- Pick **Midnight dots** in the Paper tray or Page settings for a dark writing surface. It starts with cobalt pen ink and light typed text. The pen remembers separate colors for light and dark paper.
- Choose the **Text** tool, then tap or click where you want to type. Tap existing text to edit it. Each block saves as you type. **Done** dismisses the caret. Use **Add page** for a new sheet.
- Select the hand to pan. Page settings offer zoom levels. A page rail appears in wider windows, and the bottom controls work in compact layouts.
- Choose **Open PDF → Import a copy** on the shelf for a local working copy. Export from the editor to create a PDF with the visible pages, text, and marks. The original notebook keeps its editable strokes. PDF exports are for reading and sharing; interactive forms and links are not preserved.
- Notebooks save on the current device. For automatic write-back, open a linked PDF as described below.

## Write with Apple Pencil on iPad

Folio uses PencilKit for live ink on iPad and iPhone. **Monoline** starts with an even width. Choose **Pen** or **Fountain** in the brush options for a pressure-sensitive line. The notebook keeps the original stroke curve and tip as you change pages, zoom, or reopen the app. Linked PDFs include an editable ink path and the stroke’s rendered appearance.

On iPad, turn on **Page settings → Write with Apple Pencil** to write with the Pencil and scroll with one finger. Folio also respects **Only Draw with Apple Pencil** in iPad Settings. **Continuous** is the default for Pencil-only writing unless you choose a different scrolling mode.

Under **Page settings → Scrolling**, choose **Continuous** to scroll directly between existing pages or **Page by page** to use page buttons and thumbnails. **Endless paper** extends a notebook as you scroll, with no gaps between sections. Folio saves the extra area once you edit it and exports the saved sections as PDF pages. A stroke that crosses a section boundary can be clipped. Existing PDFs offer Continuous and Page by page. [See Endless paper on iPad](docs/screenshots/ipad-endless-paper.png)

Choose **Free canvas** in **Page settings → Scrolling** for dotted paper you can explore horizontally or vertically. Use **Hand** or Pencil-only writing to pan with a finger. Pinch the page with two fingers to zoom continuously around your fingers. On Mac, pinch with the trackpad. **Page settings → Page zoom** also offers fixed zoom levels. Folio saves the areas you edit and exports each saved area as a PDF page. Strokes that cross an area boundary can be clipped. [Free canvas on iPad](docs/screenshots/ipad-free-canvas.png)

The pen and highlighter keep independent colors and widths. Tap a swatch or width dot for a quick change. The **+** color well opens the system color picker, and each brush remembers its most recent custom color. Open the brush options for the full palette and width slider. The floating pill uses Liquid Glass on iPadOS 26 and later. [iPad brush options](docs/screenshots/ipad-brush-options.png)

- **Double tap** the side of Apple Pencil Pro or Apple Pencil (2nd generation). Choose **Switch Between Current Tool and Eraser** in iPad Settings to erase a stroke and double tap back to your writing tool.
- **Squeeze** Apple Pencil Pro with **Show Tool Palette** selected to open a circular toolkit around the hovering tip. Tap a tool, the color swatch, or the stroke-width icon. Squeeze again, tap outside the ring, or tap its center to dismiss it. Without a hover location the toolkit opens in the center of the editor. The **Pencil toolkit** button beside Page settings opens the same ring. [See the circular toolkit on iPad](docs/screenshots/ipad-pencil-toolkit.png)
- Change either gesture in **Settings → Apple Pencil**. Folio also supports the previous-tool, color-palette, and ink-attributes actions where iPadOS offers them. [Apple Pencil settings](https://support.apple.com/guide/ipad/ipadc55b6c7a/ipados)

## Solve and plot math on the page

- In the **Text** tool, type an expression followed by `=` to use Apple's keyboard math suggestions on iOS/iPadOS 18 or macOS 15 and later.
- With the **Pen**, write `12 × 8 =`. Tap the answer to write it beside the calculation. Folio uses the original ink color and adds erasable strokes.
- Write a linear or quadratic equation with one unknown, such as **3t + 2 = 14** or **θ² = 9**. Tap the solution to write the real roots below the equation. **Plot** shows where the difference between the two sides crosses or touches the horizontal axis.
- For a function such as **h = 3t²**, **f(t) = sin(t)**, or **distance = 2time**, pause after writing and tap **Plot**. Folio uses your variable names for the axes. Letter case is folded during recognition and calculation.
- Folio can plot powers, roots, logarithms, exponentials, and trigonometric functions. Try **v = t²**, **y = log10(x)**, **y = exp(x)**, or the sideways parabola **x = y²**. On iOS and iPadOS 18 and macOS 15 or later, previews and the full graph view use Swift Charts. The saved graph is editable ink and appears in PDF exports. [Handwritten quadratic on iPad](docs/screenshots/ipad-quadratic-graph.png) · [Apple’s Swift Charts documentation](https://developer.apple.com/documentation/Charts/LinePlot)
- On iPad or iPhone, drag a linked graph with one finger to move it on the page. Pinch on the graph to change its axis range. Lifting your fingers saves the change, and **Undo** takes it back. With **Write with Apple Pencil** on, you can write over the graph with the Pencil and scroll the notebook with a finger outside the graph. [Inline graph gestures on iPad](docs/screenshots/ipad-inline-graph.png)
- Tap the expand button to open the full graph on any device. With **Hand** or **Write with Apple Pencil** on, you can also tap the graph itself. Drag to pan the axes, pinch for continuous zoom or tap **+ / −** to adjust the range, and tap **Center graph** to return to the origin. **Done** saves the view to the notebook. [Full graph on iPad](docs/screenshots/ipad-full-graph.png)
- Folio uses the layout of your strokes to keep small marks such as decimal points and raised powers. You can draw the strokes of an equals sign before or after the rest of the equation. If readings disagree, tap **Review math** to choose a reading or edit the expression. **Lasso → Solve** also works on existing handwriting.

Once you accept an answer or plot, Folio links it to the source strokes. Erase or rewrite part of the equation with the Pen, then pause. Folio replaces the linked ink and keeps the graph’s axis range. If the new expression is incomplete or ambiguous, the old result clears and **Review math** lets you correct it. The links travel with an editable Folio notebook. An exported PDF shows the current result as ink. [Updated handwritten answer](docs/screenshots/ipad-updated-answer.png) · [Updated graph](docs/screenshots/ipad-updated-graph.png)

When opening a notebook from beta 3, Folio can recover a link if it can reproduce the saved generated strokes at their original location. Moved or manually altered legacy ink stays editable as ordinary ink.

Math recognition runs on the device using Apple's PencilKit and Vision APIs. **Page settings → Automatic math suggestions** controls the inline prompts. Answers and graphs save as editable ink, so they take part in undo, PDF export, and notebook sync. [Apple's PencilKit handwriting documentation](https://developer.apple.com/documentation/pencilkit/recognizing-handwriting-and-converting-to-text)

[Handwritten answer on iPad](docs/screenshots/ipad-math.png) · [Graph on the page](docs/screenshots/ipad-math-plot.png)

## Direct Google Drive access

Open **Cloud Files → Sign in with Google**. Folio remembers your account on this device. Tap **Choose PDFs…** when you want to grant Folio access to PDFs in Google Drive, then tap a selected PDF to open it in the editor. Writable PDFs save back to the same Drive item. Read-only PDFs open as local copies when Drive allows downloads. Use **Choose PDFs…** to add more. The direct connection works without the Google Drive app. [See Cloud Files on iPad](docs/screenshots/ipad-cloud-files.png)

Folio requests Google’s `drive.file` permission for the files you select. The existing local save queue keeps unsent edits. Before each upload, Folio checks whether the Drive PDF changed and stops if it detects another edit. Simultaneous edits can race, and Folio does not merge them. [Google Drive scopes](https://developers.google.com/workspace/drive/api/guides/api-specific-auth) · [Google Picker](https://developers.google.com/workspace/drive/picker/guides/desktop-mobile-picker)

### Sync Folio notebooks between devices

1. Sign in to Google from **Cloud Files**.
2. Open a notebook you created in Folio. Tap the cloud button near **Export PDF**, then choose **Sync with Google Drive**. Folio saves an editable `.folio` file in **My Drive → Folio Notebooks** and uploads subsequent edits automatically. [See the iPad notebook sync menu](docs/screenshots/ipad-notebook-sync.png)
3. Sign in with the same account on a second Folio device. Open the notebook from **Cloud Files → Folio notebooks**. After it downloads, you can also find it on that device’s bookshelf.

Sync is enabled per notebook. Pending edits stay on the device and retry when Folio can reach Drive. Open the notebook from Cloud Files to check the current Drive version before editing. If Folio detects a different Drive version while you have local edits, it pauses uploads. To keep both versions, choose **Import Drive version as a copy** from the notebook’s menu in Cloud Files. Deleting a local notebook leaves its Drive file available.

Google’s **External → Testing** setting makes Drive refresh tokens expire after seven days. Reconnect from Cloud Files when that happens. [Google OAuth token expiration](https://developers.google.com/identity/protocols/oauth2/#expiration)

### Configure a development build

1. Create or select a Google Cloud project and enable **Google Drive API** and **Google Picker API**. [Google Cloud API Library](https://console.cloud.google.com/apis/library)
2. In **Google Auth Platform**, configure Branding and use **External → Testing**. Add your Google account as a test user under **Audience** and `https://www.googleapis.com/auth/drive.file` under **Data Access**. [Google Auth Platform](https://console.cloud.google.com/auth/overview)
3. Create an **iOS** OAuth client with bundle ID `studio.folio.notes`. Enable the client's custom URI scheme if Google shows that setting. Use the **Client ID** and its **iOS URL scheme** from the client details. [Google OAuth client setup](https://developers.google.com/identity/sign-in/ios/start-integrating)
4. Create `Drive.local.xcconfig` beside `Drive.xcconfig` with these two settings. The example values illustrate the format.

   ```xcconfig
   FOLIO_DRIVE_CLIENT_ID = 123-example.apps.googleusercontent.com
   FOLIO_DRIVE_CALLBACK_SCHEME = com.googleusercontent.apps.123-example
   ```

5. Build the **Folio** scheme in Xcode. On a signed-in iPad, choose a disposable PDF, add a Pencil mark, wait for **Saved to Google Drive**, and check that the mark appears on the original file at drive.google.com.

`Drive.local.xcconfig` is ignored by Git. The Google refresh token is stored in Keychain. Builds without an OAuth client show the setup link in Cloud Files.

## Automatically save edits through Files or Finder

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

The Xcode UI suite switches tools, changes ink colors and widths, draws and selects handwriting, checks undo and redo, types directly on the page, and reopens notebooks. On iPad it also checks that a long stroke is visible after reopening, one finger can scroll across a page boundary with Pen selected, Endless paper saves edited sections, and the circular toolkit changes tools, colors, and widths. Unit tests cover Pencil gesture preferences, rapidly written strokes, older notebooks, and the appearance of ink in reopened PDFs. The development build was installed and launched on an iPad Air over USB. Pencil feel and physical barrel gestures still need a hands-on check.

A Drive for desktop integration check created a disposable PDF, wrote text at a selected page coordinate, reopened the notebook, and updated it again. Both automatic saves retained the same Drive file-provider item identifier. The check read the annotation back from the linked PDF and verified its text and bounds. Live upload from a signed-in iPhone or iPad has not been verified. For direct Google Drive, tests cover the picker callback, paginated PDF listing, same-file updates, the linked PDF save queue, and uploads, downloads, retries, and conflicts between two notebook libraries using test responses. A live sign-in and upload require a configured client.
