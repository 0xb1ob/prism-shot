# Contributing to PrismShot

Start with the [roadmap](TODO.md). A small, reproducible bug report is especially useful during the beta. Check existing issues before opening a new one.

## Reporting a bug

Include the PrismShot version and build, macOS version, Mac architecture, display scale, capture mode and exact steps. Compare the menu command with the shortcut if possible. For OCR, include sample text you invented, the language, and what happened when you pasted. Keep personal images, private logs and real QR codes out of reports. See [Security](SECURITY.md) for sensitive issues.

## Local development

Use macOS 15.2 or later, full Xcode with Swift 6, and a macOS 15.2 or newer SDK. Open `Package.swift` in Xcode or run the scripts from the repository root. Set `DEVELOPER_DIR` if Xcode is installed somewhere other than `/Applications/Xcode.app`.

```sh
./Scripts/build.sh
./Scripts/test.sh
LIVE_TEST=1 ./Scripts/test.sh
```

The first command builds an ad hoc signed app at `dist/PrismShot.app`. Quit an existing copy before testing a different one so they do not compete for shortcuts. The normal test suite skips tests that explicitly require a live capture session. Run the last command from a logged-in graphical session. It briefly displays synthetic windows, captures only test windows, and checks OCR, preview behavior, MP4, GIF and trim output. Temporary test clips use unique filenames and are removed after the tests.

Use `./Scripts/build.sh --install` to copy the app to `~/Applications`. A first launch from an Applications folder registers the login item. Development and installed builds use the same local library and settings. Use a separate macOS test account for retention, migration or permission testing.

For repeated installs, set `SIGN_IDENTITY="Apple Development"` if you have an appropriate certificate. The install script reuses the installed Apple Development identity when possible. Changing identities can require granting screen access again. See the [user guide](docs/USER_GUIDE.md).

## Source map

| Area | Files in [Sources/PrismShot](Sources/PrismShot) |
| --- | --- |
| Commands, preferences, launch | App, Launcher, Shortcuts, LoginItem |
| Selection and screen capture | Capture, Precision |
| Previews, pins, history, image I/O and Vision | Previews, History, Storage |
| Annotation model, rendering and interaction | Drawing, EditorModel, Board, Editor |
| Scrolling, recording and export | Motion, StreamFrames |

## Pull requests

Keep each change focused. Explain what failed, how the change addresses it, and which tests you ran. Add a regression test when practical. For interface changes, use a synthetic example in before and after screenshots. Run `git diff --check` and keep signing credentials, local captures and build products out of Git.

## Packaging a beta

Run `./Scripts/package-release.sh` in a Git checkout. It builds the committed tree at HEAD in a temporary directory. Pass a tag or commit as the first argument to package that revision. The output in `dist/` consists of a ZIP for the host architecture and its `.sha256` file. The script signs ad hoc, verifies the extracted app, and compares it to the packaged tree. It does not install the app or publish a release.

Before publishing, check the app version and build number, include the MIT license, run both test suites, and update the [changelog](CHANGELOG.md) and [known issues](TODO.md). Label ad hoc builds as prereleases.
