# Transitionals for iPhone

The iPhone app. SwiftUI, iOS 26, built for the iPhone 15 Pro Max. It calls the shared engine in `../engine` through its C interface, `pt/pt.h`.

## Run it on your iPhone

You need a Mac with Xcode 26 and [Homebrew](https://brew.sh).

```
brew install xcodegen
cd ios
xcodegen
open Transitionals.xcodeproj
```

Then in Xcode:

1. Click **Transitionals** in the left column, then **Signing & Capabilities**, and choose your Apple account under **Team**. A free account works, but the app stops opening after 7 days until you run it from Xcode again.
2. If Xcode says the bundle identifier is taken, change `com.midaswall619.transitionals` to anything unique.
3. Plug in the iPhone, pick it at the top of the window and press ▶︎. The first time, the iPhone asks you to trust the developer under **Settings → General → VPN & Device Management**, and to turn on **Developer Mode**.

Run `xcodegen` again whenever files are added. The `.xcodeproj` isn't kept in git.

## What works now

| Screen | What it does |
| --- | --- |
| First launch | Choose the language to translate into |
| Live | Point the camera and the translations are painted over the words as you look. The latest lines also show as text at the bottom |
| Live, white button | Takes a full resolution picture, reads it carefully, and saves it to Photos with the translations painted on |
| Live, red button | Records video with the translations painted into every frame, plus sound. When you stop, the video goes to Photos and its transcript opens |
| Recordings | Every recording with its timestamped transcript. Tap a line to jump to that moment. Share the video, the transcript and subtitles |
| Photo | Translate a photo already in your library |
| Documents | Photograph pages one after another. Apple's document camera finds each page's edges and straightens it. Each document is a folder with the original and translated pages and a PDF of each |
| Result | The painted photo. Original/translated switch, pinch to zoom and drag, save and share |
| Line details | Original, translation, reading confidence, number and repetition warnings, copy |
| Type | Typed or pasted text, and a rune keyboard that shows every possible reading |
| Languages | What each language can do today and which models are planned |

Low confidence gets a dashed orange outline. Lines with warnings, like a price that changed, get an orange outline, in photos and in videos. Every line works with VoiceOver.

### Recordings and transcripts

Each recording is kept in the app's folder, which the Files app shows under **On My iPhone → Transitionals → Recordings**, as four files:

- the video, with the translations burned in
- a transcript to read: every line that was on screen, when it appeared and disappeared, the original and the translation
- subtitles (`.srt`), which most video players can show over the original video
- a small `.json` file the app reads

The transcript only lists a line once the reader has seen the same words at least twice, so one bad frame doesn't add a garbled line. When the camera loses a sign for under two seconds and finds it again, it stays one entry.

### Documents

Each document is a folder in the Files app under **On My iPhone → Transitionals → Translated Documents**:

- `Original/` and `Translated/`, with one picture per page
- `<name> (original).pdf` and `<name> (translated).pdf`
- `<name> (text).txt`, every page's text with its translation
- `document.json`, which the app reads

Add more pages to a document at any time. If the app is closed while it's translating, it picks up the missing pages next time the document is opened. Rename a document from its Share menu.

### How live mode stays accurate

- It reads about three times a second, on a clean copy of the frame.
- The engine follows each sentence from frame to frame and takes a vote on its words, so a misread on one frame doesn't flash up.
- A line is only translated once readings agree, and each sentence is translated once, not every frame.
- On iPhones with three cameras it switches to the macro lens on its own for menus held close.
- Pictures from the white button are full resolution and read the careful way, with doubtful lines read again close up. They're more accurate than the live view.

## Stand-ins until the Mac test is done

The models the Mac test kit picks aren't on the phone yet. Until they are, Apple's own on-device reader (Vision) and translator (Translation framework) stand in, so the app is usable now. Both run offline: Apple's language packs download once on first use.

What that means today:

- **Spanish, German, French, Russian, Chinese, Japanese and Korean** read and translate.
- **Hindi, Greek and Hebrew** depend on what Apple supports on your iOS version. The Languages screen shows it.
- **Latin and Old Norse** are read as Roman letters but have no translator yet.
- **Hieroglyphs** can't be read yet.
- Second opinions and cultural notes arrive with the real models.
- Painted text in live mode stays where the sign was at the last read, so it trails a little when the camera moves quickly.

All of the stand-in code is in `Engine/StandIns.swift`, so swapping in the winners later touches one file and the pipeline.

## Checked so far

GitHub builds the app on a Mac for every change (the `ios-app` check). It hasn't run on a real iPhone yet, so the camera, recording and document scanning still need their first try on the phone.
