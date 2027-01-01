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

framework="$bundle/Contents/Frameworks/Sparkle.framework"
if [[ "${CAP_UPDATES:-0}" == 1 ]]; then
  [[ "${CAP_UPDATE_FEED:-}" =~ ^https://[a-zA-Z0-9.-]+/[a-zA-Z0-9._/-]+$ ]] || { echo "Expected an HTTPS CAP_UPDATE_FEED" >&2; exit 1; }
  [[ "${CAP_UPDATE_KEY:-}" =~ ^[a-zA-Z0-9+/]{43}=$ ]] || { echo "Expected a Sparkle Ed25519 public key" >&2; exit 1; }
  /usr/bin/otool -L "$binary" | grep -F '@rpath/Sparkle.framework/' >/dev/null
  /usr/bin/ditto "$(dirname "$binary")/Sparkle.framework" "$framework"
  "$plist_buddy" -c "Add :SUFeedURL string $CAP_UPDATE_FEED" "$plist"
  "$plist_buddy" -c "Add :SUPublicEDKey string $CAP_UPDATE_KEY" "$plist"
  "$plist_buddy" -c 'Add :SUEnableAutomaticChecks bool true' "$plist"
  "$plist_buddy" -c 'Add :SUAutomaticallyUpdate bool false' "$plist"
  "$plist_buddy" -c 'Add :SUAllowsAutomaticUpdates bool true' "$plist"
elif /usr/bin/otool -L "$binary" | grep -F '@rpath/Sparkle.framework/' >/dev/null; then
  echo "Unexpected updater binary. Rebuild with the correct CAP_UPDATES setting." >&2
  exit 1
elif [[ -d "$framework" ]]; then
  rm -rf "$framework"
fi

minimum_os="$("$plist_buddy" -c 'Print :LSMinimumSystemVersion' "$plist")"
icon_build="$(mktemp -d "${TMPDIR:-/tmp}/cap-icon.XXXXXX")"
trap 'rm -rf "$icon_build"' EXIT
# SwiftPM emits the constants but a hand-assembled .app also needs the Shortcuts catalog.
printf '%s\n' "$root/Sources/CapApp/App/QuestionIntent.swift" >"$icon_build/sources"
objects="$(dirname "$binary")/../../Intermediates.noindex/Cap.build/$(basename "$(dirname "$binary")")/Cap-p.build/Objects-normal/$(uname -m)"
find "$objects" \( -name 'QuestionIntent.swiftconstvalues' -o -name 'Cap-primary.swiftconstvalues' \) >"$icon_build/values"
xcrun appintentsmetadataprocessor --output "$resources" \
    --toolchain-dir "$(dirname "$(xcrun --find swiftc)")/../.." --module-name CapApp \
    --sdk-root "$(xcrun --show-sdk-path)" --xcode-version "$(xcodebuild -version | awk '/Build version/{print $3}')" \
    --platform-family macOS --deployment-target "$minimum_os" --target-triple "$(uname -m)-apple-macosx$minimum_os" \
    --source-file-list "$icon_build/sources" --swift-const-vals-list "$icon_build/values" \
    --binary-file "$binary" --bundle-identifier app.localcap.Cap --force
grep -q DraftQuestionIntent "$resources/Metadata.appintents/extract.actionsdata"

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
