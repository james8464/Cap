# Cap for macOS distribution

This workflow prepares a direct-download ZIP. The build uses the app’s production configuration and creates an executable with Apple silicon and Intel slices. The app’s declared deployment target is macOS 14.

## Local release candidate

```sh
swift test
CAP_LIVE_TEST=1 swift test
./script/release.sh --candidate
```

The candidate ZIP and its checksum are written under `dist/release-candidate/`. An `UNNOTARIZED` suffix identifies packages for local QA. The development app at `dist/Cap.app` keeps its normal build and signing flow.

## Public download

Use a team’s **Developer ID Application** certificate and its private key installed in the signing Mac’s Keychain. Set up a notarytool Keychain profile with Apple’s tools. Provide the profile’s name rather than putting passwords or API keys in the repository. [Apple distribution signing](https://developer.apple.com/developer-id/) · [Apple notarization workflow](https://developer.apple.com/documentation/security/customizing-the-notarization-workflow)

```sh
CAP_NOTARY_PROFILE=cap-notary ./script/release.sh
```

Set `CAP_SIGNING_IDENTITY` to an exact Developer ID Application certificate name or its SHA-1 fingerprint if the keychain has multiple matching certificates. `CAP_VERSION` and `CAP_BUILD` override the defaults in `Assets/Bundle/Info.plist`. Use a new build number for a new public artifact.

The script signs with Hardened Runtime and a secure timestamp. It submits a ZIP to Apple’s notary service, staples an accepted ticket to the app, creates the download ZIP, then validates the extracted copy with code signing, stapler, and Gatekeeper. An accepted run writes its ZIP, SHA-256 checksum, and Apple’s submission receipt under `dist/release/`. Checksum verification from within that directory uses `shasum -a 256 -c SHA256SUMS`.

## Release smoke test

Before distributing the public ZIP, try the downloaded archive on a clean user account. Launch Cap, work through setup, import an image, and exercise the capture shortcuts with the required macOS permissions. Check clipboard restoration, the answer in the menu bar, and an optional notification. Test both supported Mac architectures and the minimum macOS version on suitable systems.

See [Privacy](PRIVACY.md) for what Cap processes locally and what it sends to an endpoint you configure.

## Current candidate

The `1.0 (3)` candidate passed checksum, bundle metadata, Hardened Runtime signature, and ZIP extraction checks. Both executable slices declare macOS 14. The extracted app launched on Apple silicon with macOS 27.2.1. The first benchmark import opened capture review when text recognition was unavailable. A second import recognized the text and returned **1,103,735**. The production test suite had 42 passes, including live local Ollama text, OpenAI-compatible text, and vision checks. The hosted OpenCode test was skipped.

The candidate is ad-hoc signed, and Gatekeeper rejected it as a distribution artifact. This Mac has no valid Developer ID Application signing identity. Apple notarization and the post-notarization Gatekeeper assessment remain pending. The Intel executable and macOS 14 runtime were not exercised on this Mac.
