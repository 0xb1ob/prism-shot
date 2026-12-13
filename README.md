# PrismShot

A native Swift menu bar app for making screenshots and recordings on macOS 15.2 or later. It has no external package dependencies, accounts, analytics, or uploads.

Open **PrismShot.app** from `~/Applications` (your home folder’s Applications directory). The camera viewfinder stays in the menu bar when you close the panel. Reopen the app or press **⇧⌘5** to bring the panel back.

## First capture

1. Click **Enable Access** on the launcher or use a capture command. Allow PrismShot under **System Settings → Privacy & Security → Screen & System Audio Recording**. If macOS asks, choose **Quit & Reopen**. This grants the app access for direct captures. The microphone is off by default and has its own prompt.
2. With access enabled, press **⇧⌘3** for an immediate screenshot of the display under the pointer, **⇧⌘4** to drag over a region, or **⇧⌘2** to click a window. The Capture menu uses the same commands. PrismShot no longer opens a sharing picker. Press Esc or right-click to cancel a selection.
3. Paste the screenshot with **⌘V**. Each new screenshot, including a scrolling capture, replaces the previous clipboard image with a full-resolution PNG. Recordings leave the clipboard alone. You can change this in **Settings → General**.
4. On its first launch from an Applications folder, PrismShot registers to start in the menu bar at login. Turn this off in **Settings → General → Launch at login**. If macOS requires approval, the same section links to Login Items.

**If Enable Access still appears after an update**

An older local build can still be listed as enabled in macOS. Quit PrismShot. In **System Settings → Privacy & Security → Screen & System Audio Recording**, select just the PrismShot row and click **−**. Click **+**, press **⇧⌘G**, and enter `~/Applications/PrismShot.app`. Add the installed app, enable it, and reopen it. The **Enable Access** link disappears when macOS recognizes the current build. This does not affect your capture history.

## Quick Access

Previews stack in the bottom left by default. They stay on screen until you dismiss them or quit PrismShot. New captures slide in at the corner, and older ones move to make room. Use the page arrows to reach older previews when the display fills up. **Settings → Capture** lets you change the corner and maximum width. Previews fit the whole image within 144 points of height.

- Click a preview to annotate, or drag it into another app.
- Hover to reveal the corner controls for dismiss, pin, more options, annotate, text recognition, save, and copy. Click the **×** or press **⌘W** while hovering to dismiss just that preview. The menu bar has **Dismiss All Previews**.
- Dismissing a preview keeps the file in **Capture History** (**⇧⌘8**). **Restore Last Overlay** brings the most recent item back. Use **Move to Trash** to remove a file from history.
- Preview transitions follow the macOS Reduce Motion setting.

## Shortcuts

The default modifier pair is **Command + Shift**. Change shortcuts in **Settings → Shortcuts**. Click a shortcut to record another, use Delete to disable it, or press Esc to cancel. Unavailable combinations are flagged. If a shortcut is in use, free the matching command in **System Settings → Keyboard → Keyboard Shortcuts → Screenshots** or quit the other capture utility that owns it. Relaunch PrismShot to register the shortcut again. Custom assignments and disabled shortcuts are preserved on upgrade.

| Keys | Action |
| --- | --- |
| ⇧⌘1 | Capture the last selected area on the same display |
| ⇧⌘2 | Capture a window |
| ⇧⌘3 | Capture the full display |
| ⇧⌘4 | Select an area |
| ⇧⌘5 | Open All-in-One |
| ⇧⌘6 | Copy text or barcode contents from a region |
| ⇧⌘7 | Start or finish recording |
| ⇧⌘8 | Browse history |
| ⇧⌘9 | Start or finish scrolling capture |

**Precise selection.** Press Shift during a drag to constrain the selection to a square. Hold Option when releasing the mouse to fine-tune the box or press S in the selector to recall a size. Enter pixel dimensions, lock the ratio, resize at a corner, drag the interior, or nudge with the arrow keys. Return confirms. Space switches between area and window. The launcher includes 3, 5, and 10 second timers.

**Scrolling.** Select only moving content. Leave out sticky headers, scroll bars, videos, and animations. Scroll down slowly in the target app with some overlap. Scroll back a little if matching is lost. Choose Done or press ⇧⌘9 again. Enable horizontal stitching in Capture settings to scroll right instead. The stitcher caps output at 90 megapixels or 60,000 pixels along the scrolling axis. Matching can fail with repeated patterns or changing content.

**Pins.** Drag a pinned image to move it and resize it by the edges. Hover for opacity and click-through controls. Use Unlock Pins or Unpin All in the menu bar to recover a locked image.

## Annotating

The toolbar shows each shortcut on hover. Use V to select, A for an arrow, L for a line, R for a rectangle, F for a filled rectangle, O for an oval, P for pen, H for highlighter, T for text, N for a step number, B for blur, X for pixelation, D for redaction, S for spotlight, C for crop, and I for another image.

- Select a mark to move, recolor, resize, duplicate, or delete it. Double-click text to edit. Use ⌘Z and ⇧⌘Z for undo and redo.
- Drag or paste another image onto the canvas. Use the background inspector for gradients, custom colors, aspect ratio, padding, rounded corners, shadow, and a saved preset.
- Draw a crop and press Return. Rotate, flip, and resize flatten current annotations and can be undone.
- Use ⌘C to copy the result and ⌘S to export. The footer offers PNG, JPEG, HEIC, or TIFF. Use the More menu to save elsewhere, pin, or save an editable .prismshot file.
- For confidential details use solid **Redact** and share a flattened export. Blur and pixelation are visual effects. The original capture, editable project, and any recognized text in history can still contain the underlying information.

## Recording

Choose Area, Window, or Screen in the launcher’s video menu. Recording settings include frame rate, resolution, cursor, click highlights, system audio, and microphone. Stop with ⇧⌘7, the menu bar, or the floating control when available. PrismShot excludes its own controls from display recordings. Open an MP4 to play it, choose in and out times, mute, and save a trimmed copy. GIFs are silent, up to 60 seconds, 12 fps, and 960 pixels on the longest side. MP4 uses H.264 and fits within 4096 × 2304.

This version covers local capture and editing. It omits cloud sharing, camera bubbles, keystroke overlays, automatic video zooms, and multitrack video editing. Direct capture can exclude Finder desktop icons without changing the Finder preference.

## Local files

- The default export folder is **~/Pictures/PrismShot**. General settings can change this and optionally save each capture to that folder.
- Local history and its index live in **~/Library/Application Support/PrismShot/Captures**. History is kept indefinitely by default. If you choose a retention period, unstarred captures older than that limit are deleted at launch. Favorites and separately exported copies are retained. Move to Trash removes an item from the library.
- Text recognition runs locally through Vision. Text mode only copies the result. History search covers names and recognized text. Automatic indexing is optional and off by default.

## Build and test

Use a Mac with full Xcode installed. The scripts default to /Applications/Xcode.app and honor DEVELOPER_DIR without changing the system developer directory.

~~~sh
./Scripts/build.sh
./Scripts/test.sh
LIVE_TEST=1 ./Scripts/test.sh
~~~

The first command makes dist/PrismShot.app for the current Mac. Quit any running copy before using **./Scripts/build.sh --install** to update ~/Applications/PrismShot.app. A new build is signed ad hoc by default. For a stable development identity on your own Mac, run `SIGN_IDENTITY="Apple Development" ./Scripts/build.sh --install` with your development certificate available in Keychain. Subsequent installs reuse the existing Apple Development identity unless you specify SIGN_IDENTITY. macOS may request access again when the signature changes. The local build is not notarized for external distribution.

LIVE_TEST=1 adds an integration test that briefly displays a colored window, captures only that test window, records an MP4, converts it to GIF, and verifies a trimmed export. It also verifies creation, stacking and dismissal of generated preview windows. The other tests cover clipboard replacement on a private pasteboard, preview layout, rendering, project round trips, OCR and QR, shortcuts, image formats, redaction, and scrolling in both directions.
