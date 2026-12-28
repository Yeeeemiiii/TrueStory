# TrueStory

A personal iPad notebook for Apple Pencil and voice memos, in German and English.

- **Notebooks like OneNote, pages like GoodNotes**: a notebook per subject, a coloured section per class or lecture, and separate paper pages inside each section (lined, squared, dotted or blank). Saved on the iPad, works offline.
- **Check writing**: the iPad reads your handwriting (Apple Vision, on-device), your Mac mini's AI (Ollama) suggests spelling and grammar fixes, and you approve them first.
- **Rewrite in my handwriting**: only the corrected words are replaced, written with your own letter samples. Everything else stays your original ink.
- **Voice memos**: recorded and transcribed on the iPad. Tap any word to hear yourself say it; words light up as the audio plays.
- **Pronunciation practice**: read your own memos and notes aloud, sentence by sentence, and see which words sounded different from standard German or English. Compare your voice with the iPad's standard voice, word by word.

- **Yorùbá** (alongside German and English): your own recordings are the voice. Record a reference once, then practise and compare the pitch line of your tones with it. Yoruba memos keep the recording and you type the text, because Apple can't recognize or speak Yoruba yet. Your handwriting samples include ẹ ọ ṣ and the tone marks, so rewrites can write any tone-marked word.

Everything is free: no server hosting, no subscriptions, and your notes never leave your own devices.

---

## 1. Install on your iPad (free Apple ID)

You need: the Mac mini with **Xcode** (free from the Mac App Store), your iPad, and a USB-C cable.

1. **Get the code.** In Terminal on the Mac:
   ```sh
   cd ~
   git clone https://github.com/Yeeeemiiii/TrueStory.git
   open TrueStory/TrueStory.xcodeproj
   ```
2. **Sign in with your Apple ID.** In Xcode: *Xcode › Settings › Accounts › +* › Apple ID.
3. **Pick your team.** Click the blue *TrueStory* project in the left sidebar › target *TrueStory* › *Signing & Capabilities*. Under *Team*, choose *"Your Name (Personal Team)"*.
   If Xcode says the bundle identifier is taken, change `com.yeeeemiiii.truestory` to something unique, like `com.yeeeemiiii.truestory2`.
4. **Connect the iPad** with the cable, unlock it, and tap *Trust*.
5. **Turn on Developer Mode** on the iPad: *Settings › Privacy & Security › Developer Mode* › on. The iPad restarts.
6. In Xcode's top bar, choose your iPad as the run destination, then press **▶ Run** (⌘R).
7. The first time, the iPad will refuse to open the app. Go to *Settings › General › VPN & Device Management*, tap your Apple ID, and tap *Trust*. Then open TrueStory.

**The 7-day rule:** with a free Apple ID, the app stops opening after 7 days. Just connect the iPad and press ▶ Run again; your notes are kept. A paid Apple Developer account ($99/year) removes this limit and lets friends install through TestFlight.

## 2. Set up AI correction on the Mac mini (free)

TrueStory sends the text it read (never the ink or audio) to **Ollama** on your Mac mini. Your iPad reaches the Mac securely through **Tailscale**, at home or away.

### Ollama

1. Download Ollama from [ollama.com](https://ollama.com) and open it.
2. In Terminal, download the model (about 2 GB):
   ```sh
   ollama pull llama3.2
   ```
   Other good free models for German + English: `gemma3:4b` or `qwen2.5:7b`. If you use one, type its name in TrueStory's Settings.
3. Let Ollama accept connections from your iPad, not just the Mac itself:
   - In Ollama's settings, turn on **"Expose Ollama to the network"**, if your version has it, **or**
   - run this in Terminal and then quit and reopen Ollama:
     ```sh
     launchctl setenv OLLAMA_HOST "0.0.0.0"
     ```
4. Check it works on the Mac: `curl http://localhost:11434/v1/models`, which should list `llama3.2`.

### Tailscale

1. Install Tailscale on the Mac mini ([tailscale.com/download](https://tailscale.com/download)) and on the iPad (App Store). Sign in to **the same account** on both.
2. In the Tailscale app on the Mac, find the Mac's name (for example `mac-mini`) or its address (starts with `100.`).
3. In TrueStory on the iPad: *Settings (gear) › AI correction › Server address*, enter
   `http://mac-mini:11434` (or `http://100.x.y.z:11434`), then tap **Test connection**.

Keep the Mac mini awake for this (*System Settings › Energy › Prevent automatic sleeping*). If the Mac isn't reachable when you tap *Check writing*, TrueStory remembers the note and checks it automatically when the Mac is back. Nothing changes until you approve it.

## 3. Teach TrueStory your handwriting

*Settings › Your handwriting.* Write each letter three times in the boxes, sitting on the blue baseline. Start with the small letters, which is enough to try it out. Then add capitals, ä ö ü ß, numbers and punctuation.

For Yoruba, also do the *Yoruba letters* (ẹ ọ ṣ and capitals) and *Tone marks* (´ for high, ` for low, ¯ for mid). Write a tone mark on its own, just above the upper blue line, where it would sit over a small letter. TrueStory then places it over any letter, so à, ẹ́, ọ̀ and ń all work.

Tips:
- Write naturally, at a comfortable size. TrueStory scales your letters to match each note.
- If a corrected word needs a letter you haven't written yet, that word keeps your original ink and the review screen tells you which letters are missing.
- Until you've done capitals, small letters stand in for them; ä/ö/ü use the plain letter plus two dots.

## 4. Using it

- **New notebook** in the sidebar: give it a subject (e.g. Biology), a colour, a paper style and its first section (e.g. Lecture 1). Each class or lecture gets its own **section**: tap **+ Section** in the coloured tabs at the top, or long-press the notebook in the sidebar.
- Inside a section you see **one page at a time**. Move between pages with the arrows, the page overview strip, or by swiping left/right with a finger (when "Draw only with Apple Pencil" is on). **Add page** inserts a new page after the current one; the ⋯ menu deletes a page, changes the paper or renames the section.
- Notes from before notebooks existed are in **My notes › Earlier notes**; long notes were cut into pages.
- **Check writing** (✓ in the top bar) reads the page, asks the AI, and opens the review: removed words in red, fixes in green, a preview of the rewritten ink, and *Try another variation* if a word looks off. Tap **Approve** to apply, or edit the suggestion first.
- **Undo rewrite** (↺) brings back your ink from before the last rewrite.
- **Text** shows the approved text of the note so you can copy it.
- **Record a memo**: pick Deutsch, English or Automatic. Automatic transcribes in both and keeps the better one. Tap a word to hear it. Words underlined in orange were hard for the iPad to understand. Long-press any word to hear the standard pronunciation or practise that sentence.
- **Practise pronunciation**: tap *Practise* in a voice memo or note (or *Practise pronunciation* in the sidebar and choose one of your memos or notes). TrueStory splits it into sentences; use *Previous* / *Next* to move through them. Tap *Hear it said*, then *Record* and read the sentence. Each word turns green (standard), yellow (a bit unclear), orange (sounded like another word) or red (not heard). Tap a word to compare **Standard** and **You**.

- **Yoruba practice**: pick Yorùbá in practice, then tap *Record reference* and say the sentence the way it should sound. You can also tap *Practise* on a Yoruba memo, and the memo itself becomes the reference. Record your attempt, and TrueStory draws two pitch lines, the reference in teal and you in orange, with high, mid and low guides. Where the lines rise or fall differently, that tone sounded different.
- **Yoruba memos**: choose Yorùbá when recording (or *Transcribe › Yorùbá* on an existing memo), then type what you said.

- **Study reminders**: *Settings › Study reminders*. Turn on a daily "review your latest notes" reminder at a time you pick, and/or reminders after each lecture (the next day, after 3 days and after a week). In any section, *⋯ › Remind me to review* sets a one-off reminder. Tapping a reminder opens that section. Everything stays on the iPad.

Your files live in *Files › On My iPad › TrueStory* (Notes, Memos, Handwriting), so you can back them up.

---

## How it's built

Native SwiftUI, iPad only, iPadOS 17 or newer. No third-party packages. The typeface is [Nunito Sans](https://fonts.google.com/specimen/Nunito+Sans) (SIL Open Font License, see `TrueStory/Fonts/NunitoSans-OFL.txt`), bundled as static weights made from the Google Fonts variable font.

| Folder | What's inside |
| --- | --- |
| `TrueStory/App` | App entry and the main split view |
| `TrueStory/Notes` | Note model and storage, the PencilKit canvas, the editor and the review/approve sheet |
| `TrueStory/Handwriting` | Vision handwriting recognition, your letter samples (`GlyphLibrary`), the calibration screen, the synthesizer that writes words from your samples, and the rewriter that swaps only changed words |
| `TrueStory/Correction` | `CorrectionService` protocol, the OpenAI-compatible client used for Ollama, and the retry queue for when the Mac is away |
| `TrueStory/Voice` | Recorder, player, on-device transcription (Apple Speech), pronunciation checker, practice screen |
| `TrueStory/Shared` | Storage helpers, word diff, flow layout, settings keys |

**Swapping in a cloud AI later:** the client speaks the OpenAI chat format, so any compatible provider works by changing the server address, model and API key in Settings. A provider with a different API needs a new type that conforms to `CorrectionService`.

**How the handwriting rewrite works:** Vision returns each word with its position. Strokes are matched to words by overlap. A word diff between what was read and the approved text finds the changed words. For each one, TrueStory picks one of your samples per letter, adds small random changes in size, angle, baseline and line wobble, scales it to the size of your writing on that line, sits it on the same baseline, and uses the same pen and colour as the original word. Later words on the line slide over so spacing stays even.

**How pronunciation feedback works:** the sentence you read is transcribed by Apple's on-device recognizer, which knows standard German and English. Words it heard as a different word, didn't hear, or wasn't confident about are flagged. That catches clearly different pronunciations rather than fine accent detail. A phoneme-level model on the Mac mini could be a later upgrade.
