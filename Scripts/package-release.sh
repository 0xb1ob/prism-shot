#!/bin/bash
# Make an ad hoc beta build from a committed tree, isolated from the local installation and signing settings.
set -euo pipefail
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
cd "$(dirname "$0")/.."
commit=$(git rev-parse --verify "${1:-HEAD}^{commit}")
work=$(mktemp -d "${TMPDIR:-/tmp}/prismshot-release.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
mkdir "$work/source"
git archive "$commit" | tar -x -C "$work/source"
(
  cd "$work/source"
  SIGN_IDENTITY=- CONFIGURATION=release ./Scripts/build.sh
)
app="$work/source/dist/PrismShot.app"
binary="$app/Contents/MacOS/PrismShot"
version=$(plutil -extract CFBundleShortVersionString raw "$app/Contents/Info.plist")
arch=$(lipo -archs "$binary")
name="PrismShot-$version-macOS-$arch.zip"

# Remove local debug paths and re-sign the final executable without a personal certificate.
codesign --remove-signature "$app"
xcrun strip -S -x "$binary"
codesign --force --sign - "$app"
codesign --verify --strict --verbose=2 "$app"
if LC_ALL=C grep -aqF '/Users/' "$binary"; then
  echo "The executable contains a local user path. Check the build before publishing." >&2
  exit 1
fi
ditto -c -k --norsrc --noextattr --noacl --keepParent "$app" "$work/$name"
ditto -x -k "$work/$name" "$work/check"
codesign --verify --strict --verbose=2 "$work/check/PrismShot.app"
diff -qr "$app" "$work/check/PrismShot.app"
mkdir -p dist
mv "$work/$name" "dist/$name"
(
  cd dist
  shasum -a 256 "$name" > "$name.sha256"
  shasum -a 256 -c "$name.sha256"
)
echo "Packaged $commit in dist/$name"
