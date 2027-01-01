#!/usr/bin/env bash
set -euo pipefail

usage() {
  cat <<'HELP'
Usage: script/release.sh [--candidate|--preflight]

With no flag, sign with Developer ID, notarize, staple, and assess the archive.
Set CAP_NOTARY_PROFILE to an existing notarytool Keychain profile.
Set CAP_SIGNING_IDENTITY to select a Developer ID Application certificate if needed.
Set CAP_VERSION and CAP_BUILD to override the bundle’s version and build number.

--preflight    Check public signing prerequisites without uploading anything.
--candidate    Build a hardened, ad-hoc-signed ZIP for local QA.
HELP
}

case "${1:-}" in
  '') channel=release ;;
  --candidate) channel=release-candidate ;;
  --preflight) channel=preflight ;;
  -h|--help) usage; exit 0 ;;
  *) usage >&2; exit 2 ;;
esac
[[ $# -le 1 ]] || { usage >&2; exit 2; }

root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
plist_buddy=/usr/libexec/PlistBuddy
metadata="$root/Assets/Bundle/Info.plist"
version="${CAP_VERSION:-$("$plist_buddy" -c 'Print :CFBundleShortVersionString' "$metadata")}"
build="${CAP_BUILD:-$("$plist_buddy" -c 'Print :CFBundleVersion' "$metadata")}"
minimum_os="$("$plist_buddy" -c 'Print :LSMinimumSystemVersion' "$metadata")"

die() {
  printf '%s\n' "$*" >&2
  exit 1
}

[[ "$version" =~ ^[0-9]+(\.[0-9]+){1,2}$ ]] || die 'CAP_VERSION must have two or three numeric components.'
[[ "$build" =~ ^[1-9][0-9]*$ ]] || die 'CAP_BUILD must be a positive integer.'

name="Cap-$version-$build"
if [[ "$channel" != release-candidate ]]; then
  identities="$(/usr/bin/security find-identity -v -p codesigning)"
  identity="$(printf '%s\n' "$identities" | awk -v requested="${CAP_SIGNING_IDENTITY:-}" '
    /"Developer ID Application:/ {
      name = $0
      sub(/^[^"]*"/, "", name)
      sub(/".*$/, "", name)
      if (requested == "" || requested == $2 || requested == name) {
        count++
        hash = $2
      }
    }
    END { if (count == 1) print hash }
  ')"
  [[ -n "$identity" ]] || die 'Public packaging requires exactly one matching, valid Developer ID Application signing identity.'
  [[ -n "${CAP_NOTARY_PROFILE:-}" ]] || die 'Set CAP_NOTARY_PROFILE to an existing notarytool Keychain profile.'
  if [[ "$channel" == preflight ]]; then
    xcrun --find notarytool >/dev/null
    xcrun --find stapler >/dev/null
    printf 'Developer ID identity and notarization tools found. Profile name set, authentication untested.\n'
    exit 0
  fi
  signing=(--sign "$identity" --timestamp)
else
  name="$name-UNNOTARIZED"
  signing=(--sign -)
fi

output="$root/dist/$channel"
destination="$output/$name"
mkdir -p "$output"
[[ ! -e "$destination" && ! -L "$destination" ]] || die "An artifact already exists at $destination."
lock="$output/.$name.lock"
mkdir "$lock" || die "Another packaging run holds $lock."
staging=''
cleanup() {
  if [[ -n "$staging" ]]; then rm -rf "$staging"; fi
  rmdir "$lock"
}
trap cleanup EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
staging="$(mktemp -d "$output/.staging.XXXXXX")"

cd "$root"
build_flags=(--configuration release --arch arm64 --arch x86_64)
if [[ "${CAP_RESTRICTED_BUILD:-0}" == 1 ]]; then
  build_flags+=(--disable-sandbox -j 3)
fi
swift build "${build_flags[@]}" --product Cap
binary="$(swift build "${build_flags[@]}" --show-bin-path)/Cap"
bundle="$staging/Cap.app"
"$root/script/assemble_bundle.sh" "$binary" "$bundle" "$version" "$build"

verify_bundle() {
  local app="$1" executable="$1/Contents/MacOS/Cap" architectures arch target
  [[ "$("$plist_buddy" -c 'Print :CFBundleIdentifier' "$app/Contents/Info.plist")" == app.localcap.Cap ]]
  [[ "$("$plist_buddy" -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist")" == Cap ]]
  [[ "$("$plist_buddy" -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")" == "$version" ]]
  [[ "$("$plist_buddy" -c 'Print :CFBundleVersion' "$app/Contents/Info.plist")" == "$build" ]]
  [[ -s "$app/Contents/Resources/Cap.icns" ]] || die 'The archive is missing Cap’s icon.'
  plutil -lint "$app/Contents/Info.plist" "$app/Contents/Resources/PrivacyInfo.xcprivacy"
  architectures="$(xcrun lipo -archs "$executable")"
  for arch in arm64 x86_64; do
    [[ " $architectures " == *" $arch "* ]] || die "The archive is missing the $arch slice."
    target="$(xcrun vtool -arch "$arch" -show-build "$executable" | awk '$1 == "minos" {print $2}')"
    [[ "$target" == "$minimum_os" ]] || die "$arch executable needs macOS $target, expected $minimum_os."
  done
  /usr/bin/codesign --verify --strict --all-architectures --verbose=2 "$app"
  /usr/bin/codesign --display --verbose=4 "$app" 2>&1 | grep -E 'flags=0x[0-9a-f]+\([^)]*runtime[^)]*\)' >/dev/null
}

if [[ "${CAP_UPDATES:-0}" == 1 && -n "${identity:-}" ]]; then
  framework="$bundle/Contents/Frameworks/Sparkle.framework"
  framework_version="$framework/Versions/Current"
  for nested in "$framework_version"/XPCServices/*.xpc "$framework_version"/Autoupdate "$framework_version"/Updater.app "$framework"; do
    /usr/bin/codesign --force --options runtime --preserve-metadata=entitlements "${signing[@]}" "$nested"
  done
fi
/usr/bin/codesign --force --options runtime "${signing[@]}" "$bundle"
verify_bundle "$bundle"

if [[ "$channel" == release ]]; then
  submission="$staging/notarization.zip"
  /usr/bin/ditto -c -k --sequesterRsrc --keepParent "$bundle" "$submission"
  receipt="$staging/notarization.json"
  if ! xcrun notarytool submit "$submission" --keychain-profile "$CAP_NOTARY_PROFILE" \
      --wait --timeout 30m --output-format json > "$receipt"; then
    cat "$receipt" >&2
    die 'Notarization did not complete successfully. The public ZIP was not created.'
  fi
  if [[ "$(plutil -extract status raw -o - "$receipt")" != Accepted ]]; then
    cat "$receipt" >&2
    die 'Apple did not accept the notarization submission. The public ZIP was not created.'
  fi
  xcrun stapler staple "$bundle"
fi

package="$staging/result"
mkdir "$package"
archive="$package/$name.zip"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$bundle" "$archive"

# Verify the app after the same extraction a recipient performs.
extracted="$staging/extracted"
mkdir "$extracted"
/usr/bin/ditto -x -k "$archive" "$extracted"
verify_bundle "$extracted/Cap.app"
if [[ "$channel" == release ]]; then
  xcrun stapler validate "$extracted/Cap.app"
  /usr/sbin/spctl --assess --type execute --verbose=4 "$extracted/Cap.app"
  cp "$receipt" "$package/notarization.json"
fi

(cd "$package" && /usr/bin/shasum -a 256 "$name.zip" > SHA256SUMS && /usr/bin/shasum -a 256 -c SHA256SUMS)
[[ ! -e "$destination" && ! -L "$destination" ]] || die "An artifact already exists at $destination."
mv "$package" "$destination"
printf '%s\n' "$destination/$name.zip"
