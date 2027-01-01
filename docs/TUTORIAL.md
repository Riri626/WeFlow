# WeFlow tutorial

This walks you from an empty Mac to dictating into any app, then adds the extras one at a time. Steps 1–4 are all you need to start. The rest is optional.

1. [Install WeFlow](#1-install-weflow)
2. [Grant three permissions](#2-grant-three-permissions)
3. [Choose your dictation key](#3-choose-your-dictation-key)
4. [Dictate something](#4-dictate-something)
5. [Go hands-free](#5-go-hands-free)
6. [Teach it your words](#6-teach-it-your-words)
7. [Save text as snippets](#7-save-text-as-snippets)
8. [Turn on AI polish](#8-turn-on-ai-polish)
9. [Edit text with Command Mode](#9-edit-text-with-command-mode)
10. [Fix common problems](#fix-common-problems)

## 1. Install WeFlow

You need **macOS 26 or later** and **Xcode 26 or later**. Open Xcode once after installing it, so it can finish setting up.

In Terminal:

```bash
git clone https://github.com/Riri626/WeFlow.git
cd WeFlow
make install
```

This builds the app, copies it to Applications and opens it. Look for the **waveform icon** in your menu bar. WeFlow has no Dock icon.

## 2. Grant three permissions

WeFlow opens its **Setup** tab the first time. Grant each permission in the list:

| Permission | What it's for |
|---|---|
| Microphone | Hearing you while you hold the key |
| Accessibility | Putting the text into the app you're using |
| Input Monitoring | Noticing when you hold the dictation key |

<img src="settings-setup.png" width="560" alt="Setup tab with all three permissions granted">

You're ready when the Status section says **"Listening for fn. Try it in any text field."** If it doesn't, click **Relaunch WeFlow**.

## 3. Choose your dictation key

The default key is **fn / 🌐**. macOS may already use that key for emoji or its own dictation, so do one of these:

- **Keep fn:** go to System Settings → Keyboard and set **Press 🌐 key to** to **Do Nothing**.
- **Use another key:** click the menu bar icon → **Settings…** → **General**, then set **Hold to talk** to **Right Option ⌥** or **Right Command ⌘**.

<img src="settings-general.png" width="560" alt="General tab, where you pick the dictation key">

The rest of this tutorial says "your key" for whichever one you picked.

## 4. Dictate something

1. Open Notes and click into a new note.
2. **Hold your key.** A small pill with moving bars appears.
3. Say: *"Um, so I think, uh, we should go."*
4. **Let go.**

<img src="overlay-listening.png" width="440" alt="The listening pill">

WeFlow types:

> So I think we should go.

The "um" and "uh" are gone, even without AI. Exact punctuation depends on how you say it.

Try these too:

- Say **"new line"** or **"new paragraph"** to break up the text.
- Press **Esc** while talking to cancel.
- Lost your text? Use the menu bar icon → **Recent**, and click an item to copy it. **Insert Last Dictation** puts the latest one in again.

## 5. Go hands-free

For longer dictation, you don't have to keep holding the key:

1. **Double-tap** your key.
2. Talk for as long as you like, up to 15 minutes.
3. **Tap once** to finish, or click ■ on the pill.

<img src="overlay-handsfree.png" width="440" alt="The hands-free pill">

## 6. Teach it your words

If WeFlow misspells a name or a technical term, open **Settings → Dictionary** and add one of these:

- **The word itself**, such as `Kubernetes`. This helps WeFlow recognize it.
- **A rewrite rule**, such as `we flow -> WeFlow`. Whatever is on the left is always replaced with what's on the right.

Use a rule when the same mistake keeps happening.

## 7. Save text as snippets

Snippets turn a short phrase into longer text.

1. Open **Settings → Snippets** and click **Add Snippet**.
2. Set the trigger phrase to `my email` and the expansion to `me@example.com`.
3. Dictate *"Send it to my email, thanks."*

You get:

> Send it to me@example.com, thanks.

Choose a trigger you wouldn't say by accident, because it expands anywhere in a sentence.

## 8. Turn on AI polish

Without AI, WeFlow removes filler words but keeps everything else you said. AI polish also understands corrections, so *"meet at 2, no wait, 3"* becomes *"Meet at 3."*

Open **Settings → AI Polish** and pick a provider:

- **Claude (Anthropic API).** Paste an API key from [console.anthropic.com](https://console.anthropic.com/settings/keys). API use is billed to your account.
- **OpenAI-compatible.** Click a preset. **Ollama** and **LM Studio** run on your own Mac, so nothing is sent out. Install one and download a model in it first.
- **Off.** Basic cleanup only.

Then click **Polish This** under **Try it** to check that it works.

**What gets sent:** with an online provider, the text of your dictation leaves your Mac. So do the app name and window title, unless you turn off **Send the app name and window title for context**. With Apple's speech engine, your audio stays on your Mac.

If the AI is slow or offline, WeFlow inserts the basic cleanup instead, so you don't lose what you said.

## 9. Edit text with Command Mode

Command Mode needs AI polish from step 8.

1. Select some text in any app.
2. Hold **your key + ⌃ Control**.
3. Say what you want, such as *"make this friendlier"* or *"translate to Spanish."*
4. Let go. The result replaces your selection.

<img src="overlay-command.png" width="440" alt="The Command Mode pill">

With nothing selected, it writes new text at your cursor. Try *"write a reply saying I'm in for Thursday."*

## Fix common problems

| What happens | What to do |
|---|---|
| Nothing happens when you hold the key | Check which key is set in **Settings → General**. Then open the **Setup** tab and make sure all three permissions say Granted. If they do, click **Relaunch WeFlow**. |
| The emoji picker opens | Set **Press 🌐 key to** to **Do Nothing** in System Settings → Keyboard, or pick another key. |
| "Didn't catch that" | WeFlow heard no words. Check the input device and level in System Settings → Sound. |
| "Copied — allow Accessibility…" | Your text is on the clipboard, so press ⌘V. Then grant Accessibility in the **Setup** tab. |
| "Speech recognition got stuck" | WeFlow has reset itself. Dictate again. |
| It stays on "Transcribing…" | Press **Esc** to reset it straight away. |
| Text doesn't appear in one particular app | Set **Insert text by** to **Typing it out** in **Settings → General**. |
| Permissions stop working after a rebuild | Without an Apple Development certificate, macOS treats each build as a new app. Grant Accessibility and Input Monitoring again. |

For every setting and the developer commands, see the [README](../README.md).
