# Cap

Cap reads questions from your Mac screen. Point at a question and press **Control–Option–C**. For a graph or table, press **Control–Option–S** and drag around the whole problem. Check the recognised text before asking for an answer.

Cap uses Ollama locally by default. A built-in calculator can solve some counting problems without calling a model. You can also type a question or open an image from the menu bar. Cap is free and needs no account.

## Try a question without a model

Open **Settings → Guide → Calculator**. The first example is the same question as the screenshot below. Change 36 to 35 and watch the count update. If you’ve asked a model the same question, enter its final number under **Compare another answer**. Cap shows the difference and clears the comparison when you edit the question.

**Check by hand** has just three valid pairs. **Extra condition** adds a rule the calculator can’t handle. Try removing “and contain 5” to see why it matters. All three use the [same calculator](Sources/CapCore/CountingPractice.swift) as typed questions. The practice box never calls a model, captures your screen or writes to history.

## Try a screenshot locally

![Counting problem about nonconsecutive subsets and divisibility by seven](Tests/CapAppTests/Fixtures/cap-benchmark-input.png)

1. [Open this screenshot](Tests/CapAppTests/Fixtures/cap-benchmark-input.png) in Cap or use Control–Option–S to select the question. Check that the recognised text includes **11**, **36**, **no two consecutive** and **divisible by 7**.
2. The built-in counter should return **1,103,735**. It counts subsets by tracking how many numbers remain and the sum modulo seven. [See the exact-answer and unsupported-constraint tests](Tests/CapCoreTests/ExactCountingTests.swift).
3. To check the reasoning, select **Ollama on this Mac** and ask “Why does choosing the number 36 rule out 35?” Check that the explanation cites the consecutive-number restriction. The numerical answer above comes from the calculator. Model explanations vary.

Use a local endpoint when reviewing private material. [What leaves the Mac](PRIVACY.md)

## First run

Cap needs macOS 14 or later. Move the app to Applications before granting permissions or setting it to open at login.

1. Install and start [Ollama for macOS](https://ollama.com/download/mac), then download a model. Pick one with vision support if you want to ask about diagrams or other details that text recognition might miss. You can try the sample question before installing Ollama.
2. Open Cap from the menu bar. For screen capture, turn on Cap under **System Settings → Privacy & Security → Screen & System Audio Recording**. Reopen Cap if macOS asks. Typed questions and imported images work without this permission.
3. Press a shortcut or choose a capture command from the menu. **Settings → Answers** controls where the result goes.

| Action | Shortcut |
| --- | --- |
| Answer Question at Pointer | Control–Option–C |
| Select an Area | Control–Option–S |
| Analyze Current Window | Control–Option–W |
| Analyze Full Screen | Control–Option–A |
| Show Last Answer | Control–Option–R |

## Captures and answers

The pointer shortcut takes up to 960 × 640 points around the pointer. If the question looks cut off, use **Select a Larger Area**. In the review window you can crop the image, correct the recognized text, or send the text alone. Cap asks before sending every capture to a remote endpoint. To review local captures too, turn on **Review local captures before answering** in **Settings → Capture & Privacy**.

Cap can show the answer in the menu bar, copy written answers, or blink the Caps Lock light for a choice. A is one blink, B is two, and so on. To check your keyboard, open **Settings → Answers → Caps Lock Timing → Blink Twice**. To undo an automatic copy, choose **Restore Previous Clipboard** while the Cap answer is still on the clipboard.

Open the full answer to see the explanation, figure readings, and any assumptions the model reported. **Review needed** means Cap held back automatic delivery. **Edit Capture & Retry** brings the source back so you can correct it before trying again. Open dropdown choices are available if you enable the reader and give Cap Accessibility access.

**Deep analysis** gives supported models more room to work. When Cap can solve a counting problem exactly, the answer shows the recurrence and the values it used.

## Use another model provider

Go to **Settings → Models → Add Endpoint**. Choose a preset or enter the full inference URL, protocol, and model ID. Cap speaks OpenAI Chat Completions, OpenAI Responses, Anthropic Messages, and Gemini Generate Content.

For an OpenCode Go subscription, choose **OpenCode Go DeepSeek Flash**. It takes text input. OpenCode’s free hosted chat models are available through the OpenCode client. Switch the provider back to **Ollama on this Mac** at any time. [OpenCode Console models](https://opencode.ai/docs/console/models/), [OpenCode Go](https://opencode.ai/docs/go/)

**Test Connection** sends a sample question and, if image input is enabled, a generated test image. Saving an endpoint puts its API key in Keychain. Your provider may charge for requests. [Cap privacy notes](PRIVACY.md)

## Build from source

You’ll need Xcode. Run this from the project folder.

```sh
./script/build_and_run.sh --verify
```

The script builds and opens the locally signed `dist/Cap.app`. Use `--build-only` to skip launching or `--logs` to see runtime messages. See the [release runbook](RELEASE.md) for universal builds and notarization. The editable icon lives in `Assets/Cap.icon`.

If you have an Apple Development signing identity, set `CAP_DEVELOPMENT_SIGN_IDENTITY` to its name or fingerprint when you build. Reuse that identity for later builds so macOS can recognize the app across updates.

## Tests

```sh
swift test
CAP_LIVE_TEST=1 swift test
```

The first command runs the local test suite. The second also tries both Ollama APIs on this Mac. Set `CAP_LIVE_VISION_MODEL` to an installed vision model to try the generated image probe. The OpenCode test uses synthetic questions and runs when `CAP_OPENCODE_API_KEY` is supplied to the test process.

The included screenshot benchmark asks a counting question with an independently checked answer of **1,103,735**. The calculator tests also compare smaller cases against exhaustive enumeration. Run `swift test --filter CountingPracticeTests` for the [Guide examples, unsupported questions and number comparisons](Tests/CapCoreTests/CountingPracticeTests.swift).
