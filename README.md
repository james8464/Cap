# Cap

Cap is a macOS app for asking questions about your screen. Cap is free and has no account or subscription. By default, general answers use an installed local Ollama model and require no API key. Cap’s exact calculator handles supported discrete counting questions independently.

## Get started

Cap targets macOS 14 or newer. Move Cap to Applications before granting macOS permissions or enabling Open Cap at login. Look for Cap in the menu bar and follow setup.

1. For general answers on your Mac, install and launch Ollama and download a local model. Choose a vision-capable model for questions that rely on images or diagrams. Cap’s example question and supported exact counting problems work without Ollama. [Ollama for macOS](https://ollama.com/download/mac)
2. To capture the screen, allow Cap in **System Settings → Privacy & Security → Screen & System Audio Recording**. Reopen Cap if macOS asks. You can import an image or type a question before granting access.
3. Choose **Select an Area** in the Cap menu or press Control–Option–S. Cap shows the result in its menu. See **Settings → Answers** to choose how Cap delivers results.

## Build locally

The development build needs Xcode and Swift.

```sh
./script/build_and_run.sh --verify
```

This builds and launches the locally signed `dist/Cap.app`. Use `--build-only` to build without launching or `--logs` to view its runtime messages. See the [release runbook](RELEASE.md) for universal archives and notarized distribution.

## Capture and answer

| Action | Default shortcut |
| --- | --- |
| Answer Question at Pointer | Control–Option–C |
| Select an Area | Control–Option–S |
| Analyze Current Window | Control–Option–W |
| Analyze Full Screen | Control–Option–A |
| Show Last Answer | Control–Option–R |

Pointer capture uses up to 960 × 640 points around the pointer. When text may be cut off, Cap offers **Select a Larger Area**. In **Review Capture**, edit the recognized text, crop the image, or leave the screenshot out. To review local captures every time, turn on **Settings → Capture & Privacy → Review local captures before answering**. Remote endpoints always require capture review. **Edit Capture & Retry** reopens the source after an answer.

The Cap status menu offers **Copy Last Answer**, **Restore Previous Clipboard**, **Ask a Question**, and **Open Question Image**. Cap uses ScreenCaptureKit for one-shot screenshots, Vision for text recognition, and optional Accessibility access for reading expanded dropdowns. The shortcut for the last answer opens its detail window. Clipboard restore is available while Cap still owns the copied contents.

Answer details show supporting evidence, figure readings, and assumptions when available. Answers marked **Review needed** hold automatic delivery until the user checks them. Other written answers copy the direct answer and send one Caps Lock pulse by default. Choices use letter or option-number pulses. **Answers → Advanced → Blink Twice** tests the Caps Lock output and restores its starting state.

Deep analysis gives supported local models a larger reasoning budget and uses the configured output limit for custom endpoints. OpenAI-compatible endpoints can optionally set a reasoning effort supported by their model. For supported exact counting problems, Cap evaluates a bounded recurrence and displays the parameter values it used. Complex questions outside that domain depend on the selected model and the available context.

## Custom AI endpoints

Open **Cap → Settings → Models → Add Endpoint**. Choose a preset or enter the full inference URL, protocol, and model ID. Cap supports OpenAI Chat Completions, OpenAI Responses, Anthropic Messages, and Gemini Generate Content. Choose **OpenCode Go DeepSeek Flash** for text input through a Go subscription. OpenCode currently reserves its free hosted chat models for its own client. Select **Ollama on this Mac** for local inference. [OpenCode Console models](https://opencode.ai/docs/console/models/), [OpenCode Go](https://opencode.ai/docs/go/)

**Test Connection** sends a sample text question and optionally a generated image to check image input. It uses the entered credentials for that test. Saving the profile stores the key in macOS Keychain. Checked **Model accepts images** makes images available during capture review. Remote providers may require their own credentials and charge for usage.

The editable icon is in `Assets/Cap.icon`. With a recent Xcode, the build packages its layered Liquid Glass asset and a static icon for older systems.

## Verification

```sh
swift test
CAP_LIVE_TEST=1 swift test
```

The opt-in tests exercise both Ollama APIs on this Mac with arithmetic questions, including the custom OpenAI-compatible route. Endpoint fixtures verify request and response handling for all four formats. The calculator tests check the complex benchmark, compare smaller instances against exhaustive enumeration, and reject extra constraints that the exact shortcut cannot represent. The image benchmark contains a counting problem with the independently verified answer **1,103,735**.

Set `CAP_LIVE_VISION_MODEL` to an installed vision model to exercise the generated image probe in Ollama. The OpenCode live test uses synthetic questions and runs only when `CAP_OPENCODE_API_KEY` is securely supplied to the test process.

The [privacy notes](PRIVACY.md) describe what stays on the Mac and what a configured endpoint receives.
