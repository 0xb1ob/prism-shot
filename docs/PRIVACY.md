# Privacy and local storage

PrismShot processes captures locally. The app has no account, upload endpoint, telemetry, or third-party SDK. Your choice of export folder, clipboard tools, cloud sync, backups and the apps you paste into can affect where copies end up.

| Feature | Default behavior | How to control it |
| --- | --- | --- |
| Screenshots | Each new screenshot replaces the current clipboard contents with a full-resolution PNG. | Turn off **Copy each new screenshot to the clipboard** in General settings. Existing clipboard contents are unaffected by changing this switch. |
| Capture history | Screenshots, recordings, and the history index stay in `~/Library/Application Support/PrismShot/Captures/` indefinitely. | Use **Move to Trash** on an item or set a retention period under **Keep local history**. |
| Export | The default destination is `~/Pictures/PrismShot/`. Automatic export is off. | Change the folder or enable automatic export in General settings. Manage exported copies separately. |
| Text recognition | Apple Vision runs locally. Automatic history indexing is off. Manual recognition on a saved item can also store text in the history index. | Use **⇧⌘6** for a clipboard-only attempt. [OCR may fail](https://github.com/0xb1ob/prism-shot/issues/1). Check what was pasted before sending it. |
| Login | The installed app registers as a login item once. | Turn off **Launch at login** in General settings. |
| Recording | Microphone and system audio are opt-in. GIFs are silent. | Review both switches under Recording settings before starting. Microphone use requires separate permission. |

## Keep or remove a capture

Dismissing a preview only hides the thumbnail. Open history with **⇧⌘8**. **Move to Trash** removes the local item from the library. Finder’s Trash, the clipboard, saved projects, exports and backups can retain copies.

If you choose a finite retention period, the app deletes expired, unstarred originals at launch. This cleanup bypasses Trash. Mark captures you want to keep as favorites or export a separate copy first.

## Before sharing

Use **Redact** for a solid cover and inspect the flattened image you intend to share. Editable `.prismshot` projects embed the source image and can reveal covered text. Blur and pixelation are visual effects. A previous clipboard image or history entry can still contain the original.

For bug reports, use a new capture showing invented data. Never include your history index, private documents, real QR codes, account details, or secrets.

## Permissions

Screen capture uses ScreenCaptureKit. The screen recording permission lets the app capture displays and windows when invoked. Review or revoke access in **System Settings → Privacy & Security → Screen & System Audio Recording** and **Microphone**. See [Apple’s screen recording controls](https://support.apple.com/guide/mac-help/mchld6aa7d23/mac).
