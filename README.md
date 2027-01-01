# Cap

Cap lets you ask about something on your Mac screen without retyping it. Point at a question and press **Control–Option–C**. If the question refers to a graph, use **Control–Option–S** and drag around both.

Before sending anything, check the text Cap picked up. A missing “no” in “no two consecutive numbers” changes the whole problem.

Cap is free and needs no account. You can also type a question or open an image from the menu bar. By default, Cap uses Ollama on your Mac. For some counting questions it can calculate the answer directly. You can try that part without installing a model or giving Cap access to your screen.

[First run](#first-run) · [Build from source](#build-from-source) · [Provider settings](#use-another-model-provider)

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

## Working in Cap

Choose **New Question** (⌘N) or **Open Image…** (⌘O) from the Cap menu. For a typed question, choose a model above the editor and add optional instructions. Press ⌘Return to ask. Open **Answer History** with ⌘Y when Cap is active. Control-click the question window toolbar to customize it.

In **Review Capture**, drag the divider to compare the image with the recognized text. Use the crop and zoom controls below the image. You can edit the text, exclude the image, or expand the app details and dropdown choices to see what will be included. Check the destination above the text before choosing **Send & Answer** for a remote model.

<details>
<summary>How to check which part of a screenshot Cap will read</summary>

### Reading order, focus and tables

Turn on **Settings → Capture → Recognize text on this Mac**. Cap keeps the position of each line while it groups paragraphs, separates side-by-side questions and reconstructs tables. The pointer shortcut uses the pointer’s actual position within the capture, even at a display edge. When there’s no clear match, Cap leaves the focus unset.

In **Review Capture**, click **Layout…**, **Tables…** or the current focus beside **Recognized Text**. The **Reading Order** sheet lets you compare the image with numbered lines. Select a line in the image or its number in the list, then choose **Done**. Focus tells the model which question to answer. It doesn’t remove the rest of the capture. Use **Crop** to limit what’s included.

- **Include layout hints** adds coarse positions, line numbers, table ranges and any focus to the prompt. Turning it off keeps the editable text in reading order. Editing the text also removes the hints and any links from app details to OCR lines.
- Table columns are separated by tabs. A blank cell stays empty. Check row and column placement against the image, especially for merged cells, unusual fonts or irregular spacing.
- Cap looks for aligned cells on macOS 14 and later. With **Deep analysis**, builds made with the macOS 26 SDK or later also use [Apple Vision document recognition](https://developer.apple.com/documentation/vision/recognize-tables-within-a-document) on macOS 26 or later when the text suggests a table. Cap checks the cells against the original OCR. If they disagree, or Vision takes longer than four seconds, Cap uses the geometric layout.

</details>

### Review and performance

Use **Draft Question** in Shortcuts or select text in another app and choose **Services → Ask Cap**. Both open a draft for review and leave submission to you. Finish or clear any existing draft first.

In capture review, press **⇧⌘L** to inspect the layout. Use the up and down arrows to change focus. The inspector exposes line selection to VoiceOver and respects Increase Contrast and Reduce Motion. Cap can include image-relative label centers for diagrams and math, and an alternate text reading of Unicode powers and fractions. The original OCR stays available for comparison. Check stacked fractions and matrix alignment against the image.

Cap retries up to four uncertain lines at twice their crop resolution. If confidence remains low, it opens review. A high score cannot guarantee the reading is correct. **Settings → About → Last image** shows preparation time, line and retry counts, image payload size and OCR reuse. Preparation excludes model inference. Clear removes the counters and cached results.

An exact repeat can reuse one accurate reading for 30 seconds. Changes in visible pixels invalidate the match. App details and dropdowns are read again. Low Power Mode defers JPEG preparation until after OCR and schedules optional rescans as background work. Image quality stays unchanged. Automatic local model selection considers installed capabilities, the image, question type and a memory budget. A manually selected model takes precedence.

## Captures and answers

To capture a specific Safari window even when another app has focus, use **More Capture Options → Choose a Window** in the menu bar or **Capture → Choose a Window** in Cap. Select a window by title and review its preview before answering. This action always opens review, even for local models.

The pointer shortcut takes up to 960 × 640 points around the pointer. For an area capture, hold Shift while dragging for a square or hold Space to move your selection. Press Escape or right-click to cancel. The live size shows pixels. Cap uses the display’s scale up to 5,120 pixels on the long side and about 14.7 megapixels total. If the question looks cut off, use **Select Again…**. In the review window you can crop the image, correct the recognized text, or send the text alone. Cap asks before sending every capture to a remote endpoint. To review local captures too, turn on **Review local captures before answering** in **Settings → Capture**.

### Read app details

Deep analysis, text recognition, screenshots, app details and open dropdown choices are enabled by default. Images sent to a vision model use High quality and up to 2,400 pixels on the long edge. Text recognition uses the original capture. Saved preferences take precedence.

Allow Accessibility for **Read app details** and **Read open dropdown choices** in **Settings → Capture**. Cap can then read labels, buttons, checkboxes, and selection states alongside the screenshot and Apple Vision text. “Matches line” means both position and text agree. “Near line” means a caption is close to a control and could be related. Point at the window you want, or center the selected area on it. This also works for a window or display capture when Cap can verify the window under the center. App support varies. If Cap can’t verify the window, it continues with your other enabled sources.

Turn on **Review local captures before answering** to see these details before local analysis. Use the review controls to exclude app details, dropdown choices, or the image, and edit the text or instructions. Crop removes both app details and choices and reads the new image. Zoom lets you check small text at actual size. Press Command–Return to submit.

### Work with answers

Cap can show the answer in the menu bar, copy written answers, or blink the Caps Lock light for a choice. A is one blink, B is two, and so on. For unlabeled choices, count rows from the top. Open the full answer to see the pulse count confirmed by macOS or whether the signal was interrupted. This checks Caps Lock state changes, so you still need to look at the keyboard to confirm the light is visible. If the signal fails or is interrupted, choose **Retry Caps Lock Signal** to repeat it without asking the model again. To check your keyboard, open **Settings → Answers → Caps Lock Timing → Blink Twice**. To undo an automatic copy, choose **Restore Previous Clipboard** while the Cap answer is still on the clipboard.

Open the full answer to see the explanation, figure readings, and any assumptions the model reported. **Review needed** means Cap held back automatic delivery. **Edit Capture & Retry** brings the source back so you can correct it before trying again. Open dropdown choices are available if you enable the reader and give Cap Accessibility access.

In **Settings → Models**, Automatic prefers vision models. With Deep analysis off, it chooses the smallest one. With Deep analysis on, it prefers the largest one whose file size fits within a third of physical memory, falling back to the smallest. File size is an estimate of memory use. A manual selection takes precedence.

If an answer takes too long, cancel to return to the capture with your edits intact. If accurate text recognition takes too long to start, Cap tries quick recognition and opens review so you can check the result. Cap checks gaps between numeric options and reads a suspected missing row again. If it cannot verify that row, check the review preview before answering.

The workspace shows the destination for each question. In the results window, expand **Source** to check the input. Use Command–E to edit and Shift–Command–C to copy the answer with its explanation. Turn on **Settings → History** to search up to 50 saved answers by question, answer, or model. The menu beside each entry lets you open, copy, or delete it.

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

The script builds and opens the locally signed `dist/Cap.app`. For an optimized local build, run `CAP_CONFIGURATION=release ./script/build_and_run.sh --verify`. Use `--build-only` to skip launching or `--logs` to see runtime messages. See the [release runbook](RELEASE.md) for universal builds and notarization. The editable icon lives in `Assets/Cap.icon`.

If you have an Apple Development signing identity, set `CAP_DEVELOPMENT_SIGN_IDENTITY` to its name or fingerprint when you build. Reuse that identity for later builds so macOS can recognize the app across updates.

## Tests

Run `swift test --filter ReadingCacheTests` for repeated imports, pixel changes, dense line ordering and generated 1,280 to 3,840 pixel rasters. Timings include local system load and may vary. `NotationTests` covers math, model routing and spatial hints.

```sh
swift test
CAP_LIVE_TEST=1 swift test
```

The first command runs the local test suite. The second also tries both Ollama APIs on this Mac. Set `CAP_LIVE_VISION_MODEL` to an installed vision model to try the generated image probe. The OpenCode test uses synthetic questions and runs when `CAP_OPENCODE_API_KEY` is supplied to the test process.

Run `CAP_LIVE_SCREEN_TEST=1 swift test --filter ScreenContextTests` from a Mac with Screen Recording and Accessibility permissions for the test runner. This opens a short-lived test window and checks window capture, text, a selected checkbox, and exclusion of editable fields. It makes no model requests.

To inspect the window layouts without launching Cap, run `CAP_UI_PREVIEWS="$PWD/evidence/hig" swift test --filter WorkspaceLayoutTests`. The tests use a bundled image and temporary preferences. The offscreen previews omit the system window controls and may omit translucent sidebar content.

Run `swift test --filter 'ReadingLayoutTests|TextLayoutTests|ScreenEvidenceTests|ScreenFusionTests|DocumentReaderTests'` to check multi-column reading order, focus selection, exclusion of stale references and table reconstruction. The Vision test renders a sample grid locally and checks the blank cell, coordinates and extracted values.

The included screenshot benchmark asks a counting question with an independently checked answer of **1,103,735**. The calculator tests also compare smaller cases against exhaustive enumeration. Run `swift test --filter CountingPracticeTests` for the [Guide examples, unsupported questions and number comparisons](Tests/CapCoreTests/CountingPracticeTests.swift).

### Safari quiz check

Open the offline practice page with `open -a Safari Tests/CapAppTests/Fixtures/practice-quiz.html`. Press Control–Option–S and drag around the question, all four rows and the Check answer button. The answer is **9**, which is **B** in row order. With signaling enabled, expect two blinks and no automatic copy. Select 9 in Safari and click **Check answer** to verify. If Cap cannot match a choice, open the full answer to review the option labels.

For a dropdown check, open `Tests/CapAppTests/Fixtures/practice-dropdown.html` in Safari. In **Settings → Capture**, check **Read open dropdown choices**. Use the arrow beside **Test Dropdown Reader** to choose Safari for this test, then open the dropdown and leave it open until the countdown ends. Clicking the main button checks the foreground app instead. The test target does not change capture shortcuts. Cap should read Paris, Tokyo, Cairo and Lisbon in that order, skipping the disabled placeholder. With the menu open, Control–Option–C should return **Tokyo** and signal twice.
