# Roadmap and known issues

The first release is a beta. This list separates reported failures from features that still need broader testing. Follow the linked issues for current results.

## Before a stable release

- [ ] **[Diagnose OCR failures](https://github.com/0xb1ob/prism-shot/issues/1)** · Reported bug. Text capture can fail to produce a usable result. A synthetic image and a cropped test window pass locally, but shortcut, preview, editor and clipboard behavior still need end-to-end checks. Reproduce the failure, add a regression fixture, and verify light, dark and multilingual samples. Until then, take a normal screenshot first and check pasted text before using it.
- [ ] **[Sign and notarize the app](https://github.com/0xb1ob/prism-shot/issues/2)** · Distribution gap. The beta ZIP uses ad hoc signing. Verify a fresh browser download, permission setup, launch at login and an update on a clean Mac. The current alternative is a [source build](README.md#build-from-source).
- [ ] **[Verify recording audio](https://github.com/0xb1ob/prism-shot/issues/4)** · Test gap. Check microphone only, system audio only, both inputs and neither. Confirm the expected audio before and after trimming, including mute and permission denial. Test a short clip before recording anything important.
- [ ] **[Harden scrolling capture](https://github.com/0xb1ob/prism-shot/issues/3)** · Experimental. Repeated rows, sticky elements and animation can break alignment. Add fixtures with known output and compare the final image for gaps or duplicates. Select only moving content and scroll slowly.

## Compatibility and usability

- [ ] Test the minimum supported macOS version on a clean account with Apple’s screenshot shortcuts still enabled. Verify conflict messages and reassignment.
- [ ] Check selection, last-area capture, pins and preview pages across mixed-scale displays, negative display origins, full-screen Spaces and monitor disconnects.
- [ ] Verify that hovering and pressing **⌘W** closes only the preview while another app is frontmost. Check pointer exit, keyboard navigation, VoiceOver and Reduce Motion.
- [ ] Measure memory use for long scrolling captures, large editable projects and a full day of history. Add a storage usage indicator before introducing automatic cleanup changes.
- [ ] Test the build on Intel hardware before advertising Intel support or shipping a universal archive.

## Covered in this beta

- [x] Cap preview height, keep older previews reachable, and test layout in all four corners.
- [x] Check replacement of clipboard images on a private test pasteboard.
- [x] Verify that the editor gradient stays within the artwork and opaque redactions survive a later blur.
- [x] Capture a generated window, record a short video, trim it and export a GIF in a graphical test session.

[Report another issue](https://github.com/0xb1ob/prism-shot/issues/new/choose) with reproduction steps and synthetic examples. See [Contributing](CONTRIBUTING.md) for the test commands.
