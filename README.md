# Verba

**Speak once. Paste anywhere.**

Offline voice-to-text for macOS (Spanish and English), using [TinyASR](https://huggingface.co/TelegramMessenger/TinyASR).

| Action | Shortcut |
| --- | --- |
| Dictate at the cursor (not saved) | Hold right ⌘ |
| Start a long recording (saved with audio) | Right ⌘ + ↓ |
| Stop a long recording | Stop in the notch, or right ⌘ + ↓ |

Both shortcuts can be changed in Settings.

## Build

Needs Xcode and Rust. The first build downloads TinyASR at a pinned revision; the app itself never uses the network.

```sh
scripts/build.sh        # creates build/Verba.app
open build/Verba.app
```

Grant **Microphone** and **Accessibility** when asked (Accessibility powers the shortcuts and pasting).

Transcribe a 16 kHz mono file without the UI:

```sh
build/Verba.app/Contents/MacOS/Verba --transcribe audio.wav [auto|es|en]
```

Recordings are stored in `~/Library/Application Support/Verba`.
