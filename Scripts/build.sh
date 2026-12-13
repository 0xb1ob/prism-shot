#!/bin/bash
set -euo pipefail
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
cd "$(dirname "$0")/.."
config=${CONFIGURATION:-release}
swift build -c "$config"
app="dist/PrismShot.app"
mkdir -p "$app/Contents/"{MacOS,Resources}
cp Resources/Info.plist "$app/Contents/"
cp LICENSE "$app/Contents/Resources/LICENSE"
cp ".build/$config/PrismShot" "$app/Contents/MacOS/"
if [[ ! -f .build/PrismShot.icns || Scripts/Icon.swift -nt .build/PrismShot.icns ]]; then
  mkdir -p .build/PrismShot.iconset
  swift Scripts/Icon.swift
  iconutil -c icns .build/PrismShot.iconset
fi
cp .build/PrismShot.icns "$app/Contents/Resources/"
target="$HOME/Applications/PrismShot.app"
identity="${SIGN_IDENTITY:-}"
# Keep the same development identity on updates so an ad hoc rebuild does not invalidate screen access.
if [[ ${1:-} = --install && -e "$target" ]]; then
  if [[ "$(plutil -extract CFBundleIdentifier raw "$target/Contents/Info.plist")" != local.prismshot.mac ]]; then
    echo "Different app at $target" >&2; exit 1
  fi
  if [[ -z "$identity" ]] && codesign --verify --strict "$target" 2>/dev/null; then
    identity=$(codesign -dv --verbose=2 "$target" 2>&1 | sed -n 's/^Authority=\(Apple Development: .*$\)/\1/p')
  fi
fi
codesign --force --sign "${identity:--}" "$app"
codesign --verify --strict "$app"
if [[ ${1:-} = --install ]]; then
  mkdir -p "$HOME/Applications"
  ditto "$app" "$target"
  codesign --verify --strict "$target"
  echo "$target"
else
  echo "$PWD/$app"
fi
