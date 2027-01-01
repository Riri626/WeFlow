# WeFlow

**Open-source voice dictation for macOS.** Hold a key, talk, let go, and clean, punctuated text appears in whatever app you're typing in. It's an open alternative to [Wispr Flow](https://wisprflow.ai).

<p align="center">
  <img src="docs/overlay-listening.png" width="440" alt="WeFlow listening pill">
</p>

- **Works everywhere you type.** Mail, Slack, Notes, your browser, VS Code, Cursor, the terminal, Claude.
- **Private by default.** Speech recognition runs on your Mac using Apple's on-device speech model, at no cost.
- **AI polish (optional).** Removes "um" and "uh," applies self-corrections ("2, no wait, 3" becomes "3"), fixes punctuation, formats lists, and matches the tone of the app you're in. You can use Claude, a local model through Ollama or LM Studio, or any OpenAI-compatible API.
- **Command Mode.** Select text and say "make this friendlier" or "translate to Spanish." With nothing selected, say "write a reply saying I'm in for Thursday."
- **Personal dictionary and snippets.** Teach it names and jargon (`we flow -> WeFlow`). Say "my calendar link" to type your full booking URL.
- **Never loses what you said.** If the AI is slow or offline, WeFlow pastes a basic cleanup instead. Every dictation is saved to History.

## Quick start

New here? Follow the **[step-by-step tutorial](docs/TUTORIAL.md)**.

Requirements: macOS 26 or later, and Xcode 26 or later (for the Swift toolchain).

```bash
cd WeFlow
make install        # builds WeFlow.app, copies it to /Applications, and launches it
```

Look for the waveform icon in your menu bar. On first launch, WeFlow opens its **Setup** tab. Grant these three permissions:

| Permission | Why |
|---|---|
| Microphone | To hear you while you hold the key |
| Accessibility | To paste the text into the app you're using |
| Input Monitoring | To notice when you hold the dictation key. WeFlow uses a listen-only tap and never records keystrokes. |

**If you use the fn / 🌐 key** (the default), go to System Settings → Keyboard and set **"Press 🌐 key to" → Do Nothing**. Otherwise macOS opens the emoji picker every time you dictate. You can also switch the dictation key to Right Option or Right Command in Settings → General.

## Using it

| Do this | Get this |
|---|---|
| **Hold fn**, speak, release | Your words, cleaned up, at the cursor |
| **Double-tap fn** | Hands-free mode. Tap fn again (or click ■) to finish. |
| **Hold fn + ⌃ Control** | Command Mode: rewrite the selection, or generate new text |
| **Esc** | Cancel |
| **Esc** while it's polishing or typing | Stop before (or partway through) inserting |
| Menu bar → **Insert Last Dictation** | Insert your last dictation again |
| Menu bar → **Recent** | Copy any recent dictation |

## Pasting vs. typing

Settings → General → **Insert text by**:

- **Pasting** (default). Instant. WeFlow puts the text on the clipboard, presses ⌘V, and then restores your clipboard. Apps see this as a paste, and a whole dictation arrives at once.
- **Typing it out.** WeFlow sends one keystroke per character, which works in apps that block pasting. Its speed is adjustable with a slider, from 30 to 3,600 words per minute (default 1,800, about 150 characters per second). Typing stops by itself if you switch to another app, so it never types into the wrong window. Slow it down if an app drops characters, which often happens with remote desktops and virtual machines. The app's own autocorrect or autocomplete may change what gets typed. In chat apps, line breaks are typed as Shift-Return so the message isn't sent early. Press Esc to stop partway.

## Spelling mistakes

Settings → General → **Make spelling mistakes** is off by default. Turn it on and WeFlow slips in the occasional typo so your text looks typed by hand: two letters swapped ("becuase"), a letter missed or doubled ("tomorow", "untill"), or the key next door ("wotk"). Under **How often**, choose **Rarely** (about 1 in 100 words), **Now and then** (about 1 in 35) or **Often** (about 1 in 7).

It only changes ordinary words of four or more letters, never their first letter, and never two words in a row. Dictionary terms, snippet text, links, email addresses, @mentions, numbers and acronyms always stay correct. It applies to everything WeFlow inserts, including Command Mode output, and History keeps the correct spelling.

With **Typing it out**, it also makes some extra slips and catches them: a short pause, a few backspaces, and the word retyped correctly. Most are caught a letter or two later. Swapped letters and wrong keys are sometimes caught only after the space. Those typos keep the word's length, so the backspaces still land in the right place even if the app autocorrected the word when the space went in. The fixed ones are extra, so the number of typos left in your text stays the same.

The typos that stay can still be fixed by the app's own autocorrect when typing it out, usually as soon as the next space is typed. This includes Google Docs and anything that uses macOS's "Correct spelling automatically." Use **Pasting**, or turn autocorrect off in that app, to keep them.

## AI polish

Open Settings → **AI Polish** and pick a provider:

- **Claude.** Paste an API key from [console.anthropic.com](https://console.anthropic.com/settings/keys). The default model is `claude-opus-5-5` at low effort. Switch to `claude-haiku-4-5` from the **Choose** menu for the lowest latency. WeFlow also turns on the API's server-side fallback, so a request that a safety classifier declines is retried on Anthropic's recommended fallback model instead of failing.
- **OpenAI-compatible.** Presets for Ollama (`http://localhost:11434/v1`), LM Studio, OpenAI and Groq. With Ollama, everything stays on your Mac.
- **Off.** Uses deterministic cleanup only: filler words, "new line" and "new paragraph," capitalization, plus your dictionary and snippets.

The **Try it** box on the same tab runs a sample sentence through your setup and shows how long it took.

With **"Send the app name and window title"** on, the AI writes an email like an email and a Slack message like a Slack message. For browsers, it reads the tab title, for example "Inbox – Gmail."

## Speech engines

Settings → **Speech**:

- **Apple on-device** (default). Uses the macOS 26+ `SpeechAnalyzer` API. Audio streams to the model while you talk, so the transcript is ready the moment you let go. The model downloads once and works offline.
- **Whisper API.** Any OpenAI-compatible `/audio/transcriptions` endpoint. There are presets for Groq (`whisper-large-v3-turbo`, very fast), OpenAI, and a local server such as [speaches](https://github.com/speaches-ai/speaches).

## Privacy

| Setup | What leaves your Mac |
|---|---|
| Apple speech + AI polish off | Nothing |
| Apple speech + Ollama / LM Studio | Nothing |
| Apple speech + Claude / OpenAI / Groq | The text transcript (plus app name and window title, if enabled) |
| Whisper API | Your audio, sent to the server you configured |

API keys are stored in your login Keychain. History lives in `~/Library/Application Support/WeFlow/history.json`. You can turn it off or clear it in Settings → History.

## Developing

```
Sources/WeFlow/
  App/            main.swift, AppDelegate, DevTools (CLI test hooks)
  Core/           DictationController (state machine), HotkeyMonitor, AppContext, Permissions
  Audio/          AudioRecorder (AVAudioEngine), streaming converter, WAV encoder
  Transcription/  AppleSpeechTranscriber (SpeechAnalyzer), WhisperAPITranscriber
  Polish/         Polisher (prompts + fallbacks), LLM clients, TextRules (cleanup/dictionary/snippets), Typos
  Output/         TextInserter (paste + clipboard restore, selection capture)
  UI/             Overlay pill, menu bar, Settings window
  Store/          AppSettings, Keychain, HistoryStore
scripts/          build-app.sh (bundle + sign), make-icon.swift
```

```bash
make app                                         # build build/WeFlow.app
make test                                        # text-rule self-test
swift build && .build/debug/WeFlow --transcribe sample.wav   # run an audio file through speech-to-text
.build/debug/WeFlow --polish "um so like, meet at 2 no 3"    # run text through your AI polish settings
.build/debug/WeFlow --snapshot /tmp/weflow-shots              # render Settings + overlay to PNGs
```

Tip: `say -o sample.aiff "um, so I think we should meet at two, no, three"` makes a test clip.

**Signing.** `build-app.sh` signs with your Apple Development certificate if it finds one. That keeps macOS permissions intact across rebuilds. Without a certificate, it signs ad hoc, and you'll need to re-grant Accessibility and Input Monitoring after each rebuild. To pick a specific identity, set `WEFLOW_SIGN_IDENTITY`.

## How WeFlow compares to Wispr Flow

WeFlow covers Wispr Flow's core loop: hold to talk, AI cleanup, app-aware tone, Command Mode, dictionary, snippets and history. It doesn't have Wispr Flow's iOS, Windows or Android apps, cross-device sync, or team features. It's a single native Mac app with no account, no subscription and no server.

## License

MIT. See [LICENSE](LICENSE).
