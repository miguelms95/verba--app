<p align="center">
  <img src="docs/logo.png" width="128" alt="Verba logo">
</p>

<h1 align="center">Verba</h1>

<p align="center"><b>Talk, don't type. Offline.</b></p>

<p align="center">
  Native macOS voice-to-text in Spanish and English, running entirely on your Mac.<br>
  The whole app weighs less than 50 MB, speech model included.
</p>

<p align="center">
  <a href="https://github.com/miguelms95/verba--app/releases/latest"><b>Download the latest .dmg</b></a>
</p>

## Why "Verba"?

*Verba* is Latin for "words" (the plural of *verbum*). It comes from the old saying *verba volant, scripta manent*: "spoken words fly away, written words remain". That is what the app does: it catches what you say and leaves it written.

## Features

- **Tags:** label recordings, filter by tag, and tag several at once. Saved in the Markdown file.
- **Replacements:** rules like `Shavon => Siobhan` fix words the model gets wrong.
- **Subtitles:** export any transcribed recording as `.srt`.
- **Player:** waveform, speed control and ±10 s skips. Switch to Sentences and click one to hear it.
- **Help:** a short tour of the main features, shown on first launch.
- **Three interface languages:** English, Spanish and French. It follows your system, or pick one in Settings. Speech is transcribed in Spanish and English.
- **Dictate anywhere:** hold right ⌘, speak, release. The text is pasted where your cursor is.
- **Meetings and notes:** press right ⌘ + ↓ and stop from the notch when you're done. Your microphone and the call audio are written down as "Me" and "Others"; if nobody else speaks, it's a plain note. Nothing is saved when no speech is recognized.
- **Lives in the notch:** a recording indicator with timer and level meter, without stealing focus.
- **Light, dark or system theme.**
- **Live text:** see the words appear under the notch as you speak (can be turned off).
- **Works offline:** audio and text never leave your Mac. The update check, which you can turn off, is the only network request.
- **Fast:** speech recognition by [TinyASR](https://huggingface.co/TelegramMessenger/TinyASR).
- **Spanish and English**, detected automatically or chosen by you, with punctuation.
- **Plain files:** each recording is saved as Markdown (date, optional title, transcript) next to its audio, in `~/verba` or any folder you pick.
- **History:** search, edit transcripts (saved as you type), play back, rename, copy, transcribe again and delete.
- **Personal dictionary:** add names and jargon so they are more likely to be spelled right.
- **Update notices:** checks GitHub once a day for new releases; can be turned off in Settings.
- **Import audio:** drop audio or video files on the window to transcribe them.
- **Paste again or cancel:** repeat the last dictation, or throw away a recording.
- **Your shortcuts:** change them in Settings.
- **Menu bar:** keeps working with the window closed.

| Action | Default shortcut |
| --- | --- |
| Dictate at the cursor (not saved) | Hold right ⌘ |
| Start or stop a meeting | Right ⌘ + ↓ |
| Paste the last dictation again | Right ⌘ + ↑ |
| Cancel a recording | Right ⌘ + Esc |
| Import audio | ⌘O |
| Recordings / Help / Settings | ⌘1 / ⌘0 / ⌘, |
| Delete the selected recording | ⌫ |
| Zoom in / out / reset | ⌘+ / ⌘− / ⌥⌘0 |

## Install

Requires macOS 14 or later on Apple Silicon. The download is about 40 MB and the installed app under 50 MB.

1. Download the `.dmg` from [Releases](https://github.com/miguelms95/verba--app/releases/latest) and drag **Verba** to Applications.
2. Open it and allow **Microphone** and **Accessibility** (used for the shortcuts and pasting).

## Build from source

Needs Xcode and Rust. The first build downloads TinyASR at a pinned revision.

```sh
make run        # build and launch
make watch      # rebuild and relaunch on every change
make install    # copy to /Applications
make dmg        # build/Verba-<version>.dmg, notarized if you have a Developer ID
```

Transcribe a 16 kHz mono file without the UI:

```sh
build/Verba.app/Contents/MacOS/Verba --transcribe audio.wav [auto|es|en]
```

## Release

Before tagging, update "What's new" in `.github/release-notes.md`: it is the release description. Pushing a tag builds, signs, notarizes and publishes the `.dmg`:

```sh
git tag v0.5.0 && git push origin v0.5.0
```

The workflow needs these repository secrets: `MACOS_CERT_P12` (the Developer ID Application certificate and key, exported as `.p12`, base64), `MACOS_CERT_PASSWORD`, `APPLE_ID`, `APPLE_TEAM_ID` and `APPLE_APP_PASSWORD` (an app-specific password).

## Credits

Speech recognition: [TinyASR](https://github.com/dkaraush/tinyasr) (Apache 2.0). Voice activity detection: [Silero VAD](https://github.com/snakers4/silero-vad) (MIT). See [third-party notices](Resources/THIRD-PARTY-NOTICES.txt).

Author: [miguelms.es](https://miguelms.es)
