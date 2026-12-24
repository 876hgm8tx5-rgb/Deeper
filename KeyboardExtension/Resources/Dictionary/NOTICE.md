# Offline RU/EN frequency-ranked prefix indexes

Deeper includes compact two-character completion indexes derived from the first 60,000 entries of the small_en and small_ru word-frequency lists in rspeer/wordfreq, pinned to immutable commit 912caf64b657478d1dff1138efdc078947d54bb1.

The wordfreq software is Apache-2.0. Its word-frequency data is distributed under Creative Commons Attribution-ShareAlike 4.0 International (CC BY-SA 4.0). The generated en_prefix_index.json and ru_prefix_index.json resources are derived from that data and are distributed under the same CC BY-SA 4.0 terms. The source project documents that the frequency snapshot reflects usage through approximately 2021.

The indexes retain at most 16 frequency-ranked candidates per two-character prefix, plus the three most frequent words for next-word fallback. They are loaded lazily, one language at a time, after the keyboard has appeared and the user types a two-character prefix. The keyboard never reads the full source wordlists at runtime.

Deeper also uses the iOS on-device UITextChecker dictionary and the user's supplementary keyboard lexicon. Words typed or accepted by the user are learned locally in the Deeper App Group; no typed text is uploaded.

The resources are generated during CI by Scripts/prepare_wordlists.py before XcodeGen runs. For a local build, install msgpack and run that script.

Pinned source files:
- https://github.com/rspeer/wordfreq/blob/912caf64b657478d1dff1138efdc078947d54bb1/wordfreq/data/small_en.msgpack.gz
- https://github.com/rspeer/wordfreq/blob/912caf64b657478d1dff1138efdc078947d54bb1/wordfreq/data/small_ru.msgpack.gz
