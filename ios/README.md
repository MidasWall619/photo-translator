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
| Photo | Take or choose a photo, and say what language it's in or let it detect |
| Result | Outlines appear, then translations are painted over the words in the sign's colours. Original/translated switch, pinch to zoom, save and share |
| Line details | Original, translation, reading confidence, number and repetition warnings, copy |
| Type | Typed or pasted text, and a rune keyboard that shows every possible reading |
| Languages | What each language can do today and which models are planned |

Low confidence gets a dashed orange outline. Lines with warnings stay outlined in orange. Every line works with VoiceOver.

## Stand-ins until the Mac test is done

The models the Mac test kit picks aren't on the phone yet. Until they are, Apple's own on-device reader (Vision) and translator (Translation framework) stand in, so the app is usable now. Both run offline: Apple's language packs download once on first use.

What that means today:

- **Spanish, German, French, Russian, Chinese, Japanese and Korean** read and translate.
- **Hindi, Greek and Hebrew** depend on what Apple supports on your iOS version. The Languages screen shows it.
- **Latin and Old Norse** are read as Roman letters but have no translator yet.
- **Hieroglyphs** can't be read yet.
- Second opinions and cultural notes arrive with the real models.

All of the stand-in code is in `Engine/StandIns.swift`, so swapping in the winners later touches one file and the pipeline.

## Not yet checked

This was written without a Mac, so it hasn't been compiled. Expect a few small fixes on the first build. Paste any Xcode errors into the project thread.
