# Cap privacy

## Capture and model processing

Cap takes an image-only screenshot when you invoke a capture command. macOS controls Screen Recording access. Cap does not record audio or watch the screen between captures.

Both app readers are enabled by default. They work only with macOS Accessibility permission. You can turn either off in **Settings → Capture**. Saved choices are preserved.

- **Read app details** checks one window under the pointer or the center of your capture. Cap compares its position and owner against the screenshot target, then checks the bounds and visibility of individual elements. It can include static text, accessibility labels and control states. Accessibility labels can differ from printed text. This reader skips text entry fields, including password fields. Visible text in a screenshot can still appear in the image or in Apple Vision results.
- **Read open dropdown choices** reads the expanded options from the active app during pointer capture or when you run its test.

When text recognition is enabled, Cap uses on-device Vision and the positions of visible text to group paragraphs, separate questions and reconstruct tables. Pointer capture can identify a nearby text line. With app details enabled, Cap can match visible labels and control states to numbered text lines. These steps require no additional permissions.

Cropping discards the original layout, app details and dropdown choices and analyzes the new image. Imported images and typed questions don’t trigger these readers.

Cap keeps screenshot data in memory while it prepares the question or displays its source. Screen text recognition uses Apple Vision on your Mac. By default, Cap requests answers from a model running in local Ollama. General screen questions can include the recognized text, the screenshot if enabled and supported by the model, and any enabled app details, dropdown choices or instructions.

## What goes to a remote provider?

- **Screen captures and imported images.** Cap shows you the recognized text, app details, dropdown choices, instructions and image before sending them. The prompt can include line numbers, approximate regions such as “top right”, table boundaries, a focus line and app details linked to text. The raw desktop coordinates and element rectangles stay on this Mac. To exclude these hints, open the reading order sheet and turn off **Include layout hints**. The reading order and table separators remain in the text. Editing recognized text removes positional hints. App labels and the screenshot may independently contain that text. You can edit the instructions, crop the image, and exclude the image, app details or dropdown choices independently.
- **Typed questions.** When you press submit, your question goes directly to the selected endpoint.
- **Connection tests.** Cap sends a synthetic question and, if enabled, a generated test image.

Your provider’s policies and account terms apply to these requests.

Model requests use the credentials you configure. Cap rejects HTTP redirects and disables cookies, the HTTP response cache, and automatic credential storage for model requests.

## Data on your Mac

- Cap stores preferences and endpoint settings in macOS preferences. It stores endpoint API keys in your Mac’s Keychain.
- Answer history is off initially. When enabled, Cap keeps up to 50 answers locally with a short text preview of each question. Use the menu beside an entry to delete it or **Settings → History → Clear History** to delete all entries.
- Auto-copy and answer notifications follow your settings. Answer text can appear on the clipboard, in the menu bar, or in system notifications. **Restore Previous Clipboard** works while Cap still owns the clipboard contents.
- Cap has no account, analytics service, or developer-operated inference server. Local diagnostic logs record operational events.

You can withdraw Screen Recording, Accessibility, and notification permissions in macOS System Settings.

## Temporary readings and updates

Cap may keep one accurate OCR result and its pixel digest in RAM for 30 seconds after recognition, with at most 1,500 lines and 256 KiB of text. The cache holds no screenshot. Cancellation, clearing history or reading statistics, memory pressure and quitting clear both OCR and model answer caches. Clearing caches leaves an active draft intact. The last reading statistics contain counts, timings and byte size only.

Services and Shortcuts place text into a draft. Sending the draft uses your selected provider. Local builds omit Sparkle. Update-enabled builds periodically request the configured HTTPS feed, which exposes the network address and standard request metadata to its host. Update requests do not include screen contents or questions.
