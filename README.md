<p align="center">
  <img src="docs/images/icon.png" width="96" height="96" alt="">
</p>
<h1 align="center">PrismShot</h1>
<p align="center">
  Capture, annotate, and record from the macOS menu bar.<br>
  Built with Swift, AppKit, SwiftUI, and ScreenCaptureKit.
</p>
<p align="center">
  <a href="https://github.com/0xb1ob/prism-shot/releases/tag/v1.2.1-beta.1"><strong>Download beta</strong></a> ·
  <a href="docs/USER_GUIDE.md">User guide</a> ·
  <a href="TODO.md">Known issues</a> ·
  <a href="LICENSE">MIT license</a>
</p>

![PrismShot’s annotation editor showing an arrow pointing to Open Image and a gradient background](docs/images/editor.png)

Press **⇧⌘4**, drag over a region, and paste with **⌘V**. The preview stays in the corner while you work. Click it to annotate, drag it into another app, or hover and press **⌘W** to dismiss it. Open history with **⇧⌘8** to find the original.

> [!IMPORTANT]
> **Beta 1.** [Text recognition can fail](https://github.com/0xb1ob/prism-shot/issues/1). Scrolling capture is experimental, and recording with both audio sources still needs verification. See the [release checklist](TODO.md) for workarounds and test coverage.

## Install

PrismShot requires **macOS 15.2 or later**. The beta download is for **Apple silicon**.

1. Download the ZIP and its SHA-256 file from the [release page](https://github.com/0xb1ob/prism-shot/releases/tag/v1.2.1-beta.1). The build is ad hoc signed and has **not been notarized**. macOS may block it. You can [build from source](#build-from-source) or review [Apple’s guidance](https://support.apple.com/en-us/102445).
2. Unzip the archive and move **PrismShot.app** to your Applications folder. Quit any old copy before replacing it.
3. Open the app, choose **Enable Access**, and allow PrismShot in **System Settings → Privacy & Security → Screen & System Audio Recording**. Choose **Quit & Reopen** if prompted.
4. Open the viewfinder menu or press **⇧⌘5**. If a shortcut shows **In use**, reassign it under **PrismShot Settings → Shortcuts**. macOS and other capture utilities may already own the combination.

## Capture and edit

| Shortcut | What it does |
| --- | --- |
| ⇧⌘1 | Repeat the last area capture |
| ⇧⌘2 | Select a window |
| ⇧⌘3 | Capture the display under the pointer |
| ⇧⌘4 | Select a region |
| ⇧⌘5 | Open the capture panel |
| ⇧⌘6 | Try text or QR capture • [OCR issue](https://github.com/0xb1ob/prism-shot/issues/1) |
| ⇧⌘7 | Start or stop an MP4 or silent GIF recording |
| ⇧⌘8 | Search local history and manage favorites |
| ⇧⌘9 | Start or finish a scrolling capture • experimental |

- **Quick Access** keeps previews up to 144 points tall. Hover to copy, save, pin, or dismiss. Use the page arrows when the stack fills your screen.
- **Annotation** supports arrows, numbered steps, text, highlighting, redaction, cropping, and custom backgrounds. Export PNG, JPEG, HEIC, or TIFF, or keep layers in a `.prismshot` project.
- **Recording** supports a window, area, or display. Trim an MP4, mute a copy, or export a GIF.

See the [user guide](docs/USER_GUIDE.md) for precise selection, shortcuts, scrolling tips, and permission troubleshooting.

## What stays on your Mac

PrismShot has no account, analytics, or upload service. It **copies new screenshots to the system clipboard**, **keeps local history indefinitely**, and **registers to launch at login** by default when installed in an Applications folder. Change these under **Settings → General**.

Dismissing a preview leaves the original in history. Editable projects can contain the original pixels beneath redactions. Review the [privacy and storage guide](docs/PRIVACY.md) before sharing captures.

## Build from source

Use full Xcode with Swift 6 and a macOS 15.2 or newer SDK. There are no third-party package dependencies.

```sh
git clone https://github.com/0xb1ob/prism-shot.git
cd prism-shot
./Scripts/build.sh
open dist/PrismShot.app
```

Use `./Scripts/build.sh --install` to install in `~/Applications` after quitting any running copy. The scripts use `/Applications/Xcode.app` unless you set `DEVELOPER_DIR`.

## Project

[Report a bug](https://github.com/0xb1ob/prism-shot/issues/new/choose) · [Contribute and run tests](CONTRIBUTING.md) · [Roadmap](TODO.md) · [Changelog](CHANGELOG.md) · [Security](SECURITY.md)

PrismShot is available under the [MIT license](LICENSE).
