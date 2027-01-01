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
CAP_NOTARY_PROFILE=cap-notary ./script/release.sh --preflight
CAP_NOTARY_PROFILE=cap-notary ./script/release.sh
```

Preflight checks the signing identity, tool availability and profile name without contacting Apple. It cannot verify authentication.

Set `CAP_SIGNING_IDENTITY` to an exact Developer ID Application certificate name or its SHA-1 fingerprint if the keychain has multiple matching certificates. `CAP_VERSION` and `CAP_BUILD` override the defaults in `Assets/Bundle/Info.plist`. Use a new build number for a new public artifact.

The script signs with Hardened Runtime and a secure timestamp. It submits a ZIP to Apple’s notary service, staples an accepted ticket to the app, creates the download ZIP, then validates the extracted copy with code signing, stapler, and Gatekeeper. An accepted run writes its ZIP, SHA-256 checksum, and Apple’s submission receipt under `dist/release/`. Checksum verification from within that directory uses `shasum -a 256 -c SHA256SUMS`.

## Release smoke test

Before distributing the public ZIP, try the downloaded archive on a clean user account. Launch Cap, work through setup, import an image, and exercise the capture shortcuts with the required macOS permissions. Check clipboard restoration, the answer in the menu bar, and an optional notification. Test both supported Mac architectures and the minimum macOS version on suitable systems.

See [Privacy](PRIVACY.md) for what Cap processes locally and what it sends to an endpoint you configure.

## Build 4 verification

The 1.0 (4) local candidate contains arm64 and x86_64 executables targeting macOS 14. Packaging verified the hardened ad-hoc signature, bundle metadata, privacy manifest syntax, extracted copy and SHA-256 checksum. The icon compiler could not build the layered catalog, so this ZIP uses the bundled static icon.

On macOS 27.2.1, the native release run passed 65 of 67 tests with no failures. The OpenCode credential and the command-line pasteboard service were unavailable. The live local practice quiz and dropdown text cases took 6.7 and 6.2 seconds respectively. These exclude capture and OCR. The Intel suites ran under Rosetta with 60 passes and seven skips (live services and pasteboard). The first Intel review test expired before the app's OCR deadline. Allowing 25 seconds for the transition fixed the test on both architectures without changing runtime behavior.

Fresh preferences were tested in an isolated defaults suite. A clean user installation, physical Intel hardware, macOS 14 and a new Safari capture with this build are still pending. The local signing preflight found no Developer ID Application identity. Public distribution requires signing, notarization and the final Gatekeeper check. This direct-download candidate has no App Sandbox entitlement. A Mac App Store build needs separate sandbox testing for Accessibility, Caps Lock feedback and file access.

## Build 3 baseline

The `1.0 (3)` candidate passed checksum, bundle metadata, Hardened Runtime signature, and ZIP extraction checks. Both executable slices declare macOS 14. The extracted app launched on Apple silicon with macOS 27.2.1. The first benchmark import opened capture review when text recognition was unavailable. A second import recognized the text and returned **1,103,735**. The production test suite had 42 passes, including live local Ollama text, OpenAI-compatible text, and vision checks. The hosted OpenCode test was skipped.

The candidate is ad-hoc signed, and Gatekeeper rejected it as a distribution artifact. This Mac has no valid Developer ID Application signing identity. Apple notarization and the post-notarization Gatekeeper assessment remain pending. The Intel executable and macOS 14 runtime were not exercised on this Mac.

## Signed update channel

Local builds have no updater dependency. To build a distribution with Sparkle, export `CAP_UPDATES=1`, set `CAP_UPDATE_FEED` to an HTTPS appcast URL you control, and set `CAP_UPDATE_KEY` to the base64 Ed25519 **public** key from Sparkle’s `generate_keys`. Store the private key in the signing keychain. Keep the same key pair across releases.

Run the normal release script with the Developer ID and notary profile above. Use Sparkle’s `generate_appcast` on a directory containing the resulting notarized ZIP and prior releases. Verify the enclosure URLs, signatures and build numbers, then publish the archives before the appcast. Test from an older signed installation on a staging feed before production. Sparkle checks automatically and requests confirmation before installation by default. **Cap → Check for Updates** starts a manual check.

Local packaging can verify the framework and metadata with a disposable public key and an invalid test feed. That does not verify a live upgrade, notarization or key continuity.
