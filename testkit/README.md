# Photo translator test kit

Finds out which models read and translate your photos best, before any app gets built. Everything runs on your Mac. After the downloads, it works with Wi-Fi off.

You need an Apple silicon Mac, [Homebrew](https://brew.sh) and about 25 GB free.

## Run it

Open Terminal, type `cd ` (with a space), drag this folder into the window and press Return. Then:

```
bash setup.sh        # installs the tools
bash kit download       # about 15 GB, once. Safe to stop and restart
bash kit check          # quick self-test on made-up signs
bash kit run            # reads and translates everything
bash kit judge          # score the results in your browser
bash kit report         # the winners
```

You can do all of this before you have any photos: 68 built-in phrases with known meanings cover every language.

## Add photos

Drop them into the matching folder in `photos/`, about 10 per language. iPhone HEIC files are fine. Run `bash kit run` again and it only does the new ones.

If you know what a photo says, add a text file with the same name. For `photos/latin/tomb.heic`, make `tomb.txt`:

```
Hic iacet corpus Marci
---
Here lies the body of Marcus
```

The top part is the original text and the bottom is the meaning. Both are optional, but the `---` line must be there. This makes scores far more reliable for languages you don't read. When the original text is there, the translators get that text, so a reading mistake doesn't count against them.

## Judging

Model names are hidden and the order is shuffled. Identical answers appear once. Use **Not sure** when you can't tell.

## What competes

| Model | Job | Goes on the iPhone? |
| --- | --- | --- |
| PaddleOCR | Reading, all except Hebrew and hieroglyphs | Yes |
| Tesseract | Reading, all except hieroglyphs | Yes |
| akhet | Reading and translating hieroglyphs | Yes, once compressed |
| Hy-MT2 1.8B | 9 of your languages | Yes |
| TranslateGemma 4B | All except hieroglyphs | Yes, may be slow |
| MADLAD-400 3B | All except hieroglyphs | Yes, once compressed |
| Hy-MT2 7B | Same 9 languages, as a yardstick | No, too big |

## Good to know

- **Old Norse** is sent through the Icelandic models. Expect rough results.
- **Runes** can't be read from photos yet. Type or paste them instead: `bash kit runes "ᚼᛅᚱᛅᛚᛏᚱ"`
- **Hieroglyph** photos show the signs it found, with their codes. Translations end with the pronunciation scholars use, in brackets. Expect up to 90 seconds or so per photo.
- **Times** are for your Mac. The iPhone will be slower.
- **Licenses:** akhet is for non-commercial use only. TranslateGemma comes under Google's Gemma terms.
- **If something fails,** the rest still runs. Run the same command again to retry, and look in `results/llama.log` for Hy-MT2 or TranslateGemma problems.
- **To remove it all,** delete this folder. PaddleOCR also keeps its models in `~/.paddlex`.
