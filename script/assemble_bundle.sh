#!/usr/bin/env bash
set -euo pipefail

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
binary="$1"
bundle="$2"
version="$3"
build="$4"
metadata="$root/Assets/Bundle"
plist="$bundle/Contents/Info.plist"
resources="$bundle/Contents/Resources"
plist_buddy=/usr/libexec/PlistBuddy

mkdir -p "$bundle/Contents/MacOS" "$resources"
install -m 755 "$binary" "$bundle/Contents/MacOS/Cap"
install -m 644 "$metadata/Info.plist" "$plist"
install -m 644 "$metadata/PrivacyInfo.xcprivacy" "$resources/PrivacyInfo.xcprivacy"
"$plist_buddy" -c "Set :CFBundleShortVersionString $version" "$plist"
"$plist_buddy" -c "Set :CFBundleVersion $build" "$plist"

minimum_os="$("$plist_buddy" -c 'Print :LSMinimumSystemVersion' "$plist")"
icon_build="$(mktemp -d "${TMPDIR:-/tmp}/cap-icon.XXXXXX")"
trap 'rm -rf "$icon_build"' EXIT
if xcrun actool --compile "$icon_build" --platform macosx --minimum-deployment-target "$minimum_os" \
    --app-icon Cap --output-partial-info-plist "$icon_build/icon.plist" "$root/Assets/Cap.icon" &&
    [[ -s "$icon_build/Assets.car" && -s "$icon_build/Cap.icns" && -s "$icon_build/icon.plist" ]]; then
  install -m 644 "$icon_build/Assets.car" "$icon_build/Cap.icns" "$resources/"
  "$plist_buddy" -c "Merge \"$icon_build/icon.plist\"" "$plist"
else
  install -m 644 "$root/Assets/Cap.icns" "$resources/Cap.icns"
  rm -f "$resources/Assets.car"
  "$plist_buddy" -c 'Add :CFBundleIconFile string Cap' "$plist"
  printf 'Using the static icon. The layered icon requires a recent Xcode.\n' >&2
fi

plutil -lint "$plist" "$resources/PrivacyInfo.xcprivacy"
