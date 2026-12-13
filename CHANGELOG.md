# Changelog

## [1.2.1 Beta 1](https://github.com/0xb1ob/prism-shot/releases/tag/v1.2.1-beta.1) · 2026-12-13

First packaged preview for Apple silicon, macOS 15.2 and later. The app reports version 1.2.1, build 4.

### Included

- Capture a region, window, whole display, or the previous selection from the menu bar or global shortcuts.
- Paste a screenshot directly, keep a stack of previews, pin a reference, or reopen a capture from local history.
- Annotate images, cover sensitive details, add a background, export an image or save an editable project.
- Record an MP4, trim or mute it, or create a silent GIF. Try manual scrolling capture with overlapping frames.

### Fixed and tested

- Clipped the background gradient to the artwork and the drawing view to the editor canvas. This keeps the toolbar and inspector visible when framing or zooming.
- Added a pixel-level regression test for gradient overflow and a test that recognizes a selected line from a real, generated window.

### Known limitations

[OCR failures](https://github.com/0xb1ob/prism-shot/issues/1) remain unresolved. Scrolling alignment is experimental. Combined audio inputs need testing. The beta uses an ad hoc signature and has not been notarized. See the [full checklist](TODO.md).
