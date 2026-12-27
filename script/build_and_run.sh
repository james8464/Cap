#!/usr/bin/env bash
set -euo pipefail

mode="${1:-run}"
root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
bundle="$root/dist/Cap.app"
binary="$bundle/Contents/MacOS/Cap"

case "$mode" in
  run|--verify|--debug|--logs|--telemetry|--build-only) ;;
  *) printf 'Usage: %s [--verify|--debug|--logs|--telemetry|--build-only]\n' "$0" >&2; exit 2 ;;
esac

cd "$root"
configuration="${CAP_CONFIGURATION:-debug}"
case "$configuration" in
  debug|release) ;;
  *) printf 'CAP_CONFIGURATION must be debug or release.\n' >&2; exit 2 ;;
esac
swift build --configuration "$configuration" --product Cap
built="$(swift build --configuration "$configuration" --show-bin-path)/Cap"

while read -r pid; do
  if [[ "$(ps -p "$pid" -o comm=)" == "$binary" ]]; then
    kill "$pid" 2>/dev/null || true
    for _ in {1..30}; do
      kill -0 "$pid" 2>/dev/null || break
      sleep 0.1
    done
    if kill -0 "$pid" 2>/dev/null; then
      printf 'Cap is still closing. Run the build again when it has quit.\n' >&2
      exit 1
    fi
  fi
done < <(pgrep -x Cap || true)

metadata="$root/Assets/Bundle/Info.plist"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$metadata")"
build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$metadata")"
rm -f "$bundle/Contents/Resources/Wallpaper.jpg"
"$root/script/assemble_bundle.sh" "$built" "$bundle" "$version" "$build"
codesign --force --timestamp=none --sign "${CAP_DEVELOPMENT_SIGN_IDENTITY:--}" "$bundle"
codesign --verify --strict "$bundle"

case "$mode" in
  --build-only) printf '%s\n' "$bundle" ;;
  --debug) xcrun lldb -- "$binary" ;;
  *)
    /usr/bin/open -n "$bundle"
    case "$mode" in
      --verify)
        for _ in {1..30}; do
          while read -r pid; do
            if [[ "$(ps -p "$pid" -o comm=)" == "$binary" ]]; then exit 0; fi
          done < <(pgrep -x Cap || true)
          sleep 0.1
        done
        exit 1
        ;;
      --logs) /usr/bin/log stream --info --style compact --predicate 'process == "Cap"' ;;
      --telemetry) /usr/bin/log stream --info --style compact --predicate 'subsystem == "app.localcap.Cap"' ;;
    esac
    ;;
esac
