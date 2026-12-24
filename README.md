# Deeper — offline iPhone keyboard

Deeper is an independent, on-device iOS keyboard. It is built from the MIT-licensed JBoard custom-keyboard foundation, with Deeper's own Russian and English layout, local dictionaries, and offline text-processing features. It does not contain Yandex executable code and has no runtime network, analytics, telemetry, cloud sync, or server dependency.

## Current implementation

- Native UIKit custom keyboard extension and SwiftUI host application.
- Russian and English QWERTY layouts, numbers and punctuation.
- Swipe left/right on the spacebar to switch RU/EN; vertical spacebar hold/drag remains cursor control.
- Frequency-ranked English dictionary and Russian dictionary generated from a pinned word-frequency snapshot at build time.
- Local prefix completions, one-edit spelling suggestions, personal words, and locally learned word pairs.
- Tap and swipe typing, shift/caps lock, auto-capitalization, backspace guard, cursor control, and haptic setting.
- Full Access is not requested. No runtime network APIs or analytics are included.

## Build and install

The rebuild/jboard-offline GitHub Actions workflow runs core unit tests, prepares the pinned Russian dictionary, builds the iOS app and keyboard extension with an Intel macOS runner, verifies the embedded keyboard extension and both language dictionaries, and packages an unsigned IPA artifact.

The IPA is unsigned and must be signed with a development certificate before installation. Its host and extension bundle identifiers are com.deeperkeyboard.app and com.deeperkeyboard.app.Keyboard.

## Offline resources and licenses

The English frequency dictionary and word-pair table are included in the repository with their original notices. The Russian list is generated from rspeer/wordfreq at pinned commit 912caf64b657478d1dff1138efdc078947d54bb1. The wordfreq software is Apache-2.0; its data is CC BY-SA 4.0. Attribution and share-alike terms are recorded in Core/Resources/ThirdPartyNotices.txt.

## Privacy

The keyboard uses the iOS text document proxy to insert and delete text in the active field. It does not send typed text to any server. Personal words, learned word pairs, and settings are stored in the keyboard extension's local defaults. iOS itself may replace third-party keyboards in secure/password fields or fields where an app disallows custom keyboards.
