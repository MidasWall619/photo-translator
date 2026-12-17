# Transitionals for Android, Windows, Mac and Linux

One web app in `web/`, wrapped by Electron for computers and Capacitor for Android. It reads text with Tesseract and translates with Mozilla's Bergamot translator and Firefox Translations models, all on the device. Languages download on first use and are kept in IndexedDB.

The iPhone app is separate (`ios/`), because it uses Apple's own reading and translation.

| Path | What it is |
| --- | --- |
| `web/js/app.js` | Screens: Camera, Photo, Type, Languages |
| `web/js/catalog.js` | Which model each language pair uses (newest list from Mozilla, with `web/data/models.json` as the offline copy) |
| `web/js/translator.js`, `translate-worker.js` | Downloads, stores and runs the translation models |
| `web/js/ocr.js` | Reads text and groups lines into sentences |
| `web/js/paint.js` | Paints translations in the sign's own colours |
| `web/js/platform.js` | Downloading and saving on each platform |
| `electron/` | The desktop window |
| `scripts/android-setup.mjs` | Camera permission, version and icon for the generated Android project |

## Run and build

Needs Node 24.

```
npm install
npm test                 # logic tests
npm start                # desktop app
npm run dist -- --linux  # or --win, --mac: install files in dist/
```

Android (needs Java 21 and the Android SDK):

```
npm run vendor && npx cap add android && node scripts/android-setup.mjs
cd android && ./gradlew assembleRelease
```

## Releases

`.github/workflows/release.yml` builds every platform on each push that changes `app/` and publishes the files as the GitHub release for the version in `package.json`. Bump the version to make a new release. [RELEASE_NOTES.md](RELEASE_NOTES.md) is the text shown on the release page.

To keep one Android signing key, so updates install over the old app, add two repository secrets: `ANDROID_KEYSTORE_BASE64` (a base64 Java keystore with an alias `transitionals`) and `ANDROID_KEYSTORE_PASSWORD`.

## Licenses

Bergamot translator: MPL 2.0. Tesseract and tesseract.js: Apache 2.0. Firefox Translations models: published by Mozilla, downloaded at run time, not stored here. Tesseract language data: Apache 2.0, downloaded at run time. Electron and Capacitor: MIT.
