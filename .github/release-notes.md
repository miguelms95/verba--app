**Talk, don't type. Offline.** Native macOS voice-to-text in Spanish and English, running entirely on your Mac.

## What's new in 0.5.0

### New features

- **Player:** a waveform you can scrub, ±10 s skips, speeds from 1× to 2×, and Space to play or pause.
- **Click a sentence to play it:** switch to Sentences in any new recording. Older recordings need "Transcribe again", which replaces their text.
- **Help page:** a short tour of the features, shown on first launch.
- **Languages:** the app is now in English, Spanish and French. Speech is still transcribed in Spanish and English.
- **Supported formats:** a "?" lists the audio and video files you can import.

### Fixes

- Tooltips now show on the recording and player buttons.

### Changes

- Help opens with ⌘0, so resetting the text zoom moves to ⌥⌘0.

## Features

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

Requires macOS 14 or later on Apple Silicon. Download the `.dmg`, drag **Verba** to Applications, then allow **Microphone** and **Accessibility**. Signed with a Developer ID and notarized by Apple.
