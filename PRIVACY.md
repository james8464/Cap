# Cap privacy

## Capture and model processing

Cap takes an image-only screenshot when you invoke a capture command. macOS controls Screen Recording access. Cap does not record audio or watch the screen between captures.

Two optional readers use macOS Accessibility. Both start off.

- **Read app details** checks one window under the pointer or the center of your capture. Cap compares its position and owner against the screenshot target, then checks the bounds and visibility of individual elements. It can include static text, accessibility labels and control states. Accessibility labels can differ from printed text. This reader skips text entry fields, including password fields. Visible text in a screenshot can still appear in the image or in Apple Vision results.
- **Read open dropdown choices** reads the expanded options from the active app during pointer capture or when you run its test.

Cropping removes the original app details and dropdown choices. Imported images and typed questions don’t trigger these readers.

Cap keeps screenshot data in memory while it prepares the question or displays its source. Screen text recognition uses Apple Vision on your Mac. By default, Cap requests answers from a model running in local Ollama. General screen questions can include the recognized text, the screenshot if enabled and supported by the model, and any enabled app details, dropdown choices or instructions.

## What goes to a remote provider?

- **Screen captures and imported images.** Cap shows you the recognized text, app details, dropdown choices, instructions and image before sending them. You can edit the text and instructions, crop the image, and exclude the image, app details or dropdown choices independently.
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
