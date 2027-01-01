# FileAtlas AI Help

## Purpose

FileAtlas offers the manual and optional AI help in three places:

- on the start screen, while no saved scan locations, recent locations, or
  indexed entries exist
- behind the AI symbol (sparkles) at the top left of the window
- in the Help menu in the menu bar

The start screen copies a question for people who are new to the app. The
other two copy a question for people who already use it and need help.

## Privacy

Both questions are fixed in the app source. They include only the app name,
general instructions, and the public manual URL for the selected app language.
They never include local paths, catalog contents, file metadata,
health data, license data, credentials, passwords, tokens, or any other user
data.

Selecting ChatGPT, Gemini, or Claude copies the prompt to the clipboard first
and then opens the selected website. FileAtlas does not open a service on its
own, paste the prompt, or submit anything. The person decides whether to paste
the text with Cmd+V and send it.

## Public Manuals

- German: <https://github.com/Schrotty74/FileAtlas/blob/main/output/pdf/FileAtlas-Handbuch.pdf>
- English: <https://github.com/Schrotty74/FileAtlas/blob/main/output/pdf/FileAtlas-Manual-EN.pdf>

## Local Service Logos

The app includes the following unmodified, local files solely
to identify the optional services. No image is downloaded at runtime.

- `FileAtlas/Resources/AI/fileatlas-chatgpt-logo.jpg`: official ChatGPT app
  icon distributed through Apple's App Store.
- `FileAtlas/Resources/AI/fileatlas-gemini-logo.svg`: official Gemini symbol
  distributed by Google.
- `FileAtlas/Resources/AI/fileatlas-claude-logo.png`: official Claude app
  symbol distributed by Anthropic.

ChatGPT and OpenAI are trademarks of OpenAI. Gemini and Google are trademarks
of Google. Claude and Anthropic are trademarks of Anthropic. Their display
does not imply a partnership or recommendation.
