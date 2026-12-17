# Transitionals

Point a phone at a sign, menu or inscription and the translation is painted over the original words. Works with no connection. iPhone first, then a lighter Android version. A personal project, not for release.

The project doc is the source of truth: https://claude.ai/artifact/DkZ6uN67K7jnDnDMeAEZkd

## Status: phase 1 ready to run, phase 2 started

- [ ] **1. Model contest on the Mac.** The [test kit](testkit/README.md) is written. Next: run it on the Mac and judge.
- [ ] **2. Shared engine.** The parts that don't depend on which models win are done and tested, with a C interface the phones call. Next: plug in the winners.
- [ ] **3. iPhone speed check** on the iPhone 15 Pro Max
- [ ] **4. iPhone app.** Started: the [app](ios/README.md) is written, with live translation, video recording with a timestamped transcript, painted pictures and a document mode that makes PDFs. Apple's on-device reader and translator stand in until phase 1 picks the models. Next: build it in Xcode on the Mac.
- [ ] **5. Hieroglyph mode**
- [ ] **6. Runes and Old Norse**
- [ ] **7. Notes and questions**
- [ ] **8. Android version**

## What's here

| Folder | What it is |
| --- | --- |
| `testkit/` | Compares the reading and translation models on your own photos |
| `ios/` | The iPhone app, in SwiftUI |
| `engine/` | Shared C++ engine for both phones. No dependencies |
| `tests/` | Engine tests |
| `tools/web-prototype.html` | The first prototype, for reference. It needs Claude, so it isn't offline |

## Engine

| Part | What it does |
| --- | --- |
| `Grouping` | Joins lines into sentences before they are translated |
| `Colours` | Finds the sign's paper and ink colors, and keeps them readable |
| `TextFit` | Wraps and sizes the translation to fit, turned sideways on tall signs |
| `Checks` | Flags changed numbers, repetition and runaway length |
| `Tracking` | Follows sentences across live camera frames and votes on their words |
| `Transcript` | Turns a recording into a timestamped transcript and subtitles |
| `Runes` | Turns runes into letters, with every possible reading |
| `Languages` | Which readers and translators to use for each language |
| `pt.h` | The plain C interface Swift and Android call, returning JSON |

Build and test:

```
cmake -S . -B build
cmake --build build
ctest --test-dir build --output-on-failure
```

Models, photos and results stay on the Mac. `.gitignore` keeps them out of the repository.

## Third-party licenses

Nothing third-party is stored here; the test kit downloads it. akhet (hieroglyphs) is CC BY-NC-SA, non-commercial only. TranslateGemma comes under Google's Gemma terms. PaddleOCR, Tesseract, Hy-MT2 and MADLAD-400 are Apache 2.0.
