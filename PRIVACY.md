# Cap privacy

## Capture and model processing

Cap takes an image-only screenshot when you invoke a capture command. macOS controls Screen Recording access. The optional Accessibility dropdown reader reads the expanded options from the active app during pointer capture or when you run its test.

Cap keeps screenshot data in memory while it prepares the question or displays its source. Screen text recognition uses Apple Vision on your Mac. By default, Cap requests answers from a model running in local Ollama. General screen questions can include the recognized text, the screenshot if enabled and supported by the model, and any dropdown choices or instructions you provide.

## What goes to a remote provider?

- **Screen captures and imported images.** Cap shows you the recognised text, dropdown choices, instructions and image before sending them. You can edit the text, crop the image or leave the image out.
- **Typed questions.** When you press submit, your question goes directly to the selected endpoint.
- **Connection tests.** Cap sends a synthetic question and, if enabled, a generated test image.

Your provider’s policies and account terms apply to these requests.

Model requests use the credentials you configure. Cap rejects HTTP redirects and disables cookies, the HTTP response cache, and automatic credential storage for model requests.

## Data on your Mac

- Cap stores preferences and endpoint settings in macOS preferences. It stores endpoint API keys in your Mac’s Keychain.
- Answer history is off initially. When enabled, Cap keeps up to 50 answers locally with a short text preview of each question. **Settings → History → Clear History** deletes those entries.
- Auto-copy and answer notifications follow your settings. Answer text can appear on the clipboard, in the menu bar, or in system notifications. **Restore Previous Clipboard** works while Cap still owns the clipboard contents.
- Cap has no account, analytics service, or developer-operated inference server. Local diagnostic logs record operational events.

You can withdraw Screen Recording, Accessibility, and notification permissions in macOS System Settings.
