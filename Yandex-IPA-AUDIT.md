# Audit of the supplied Yandex Keyboard IPA

Audit date: 2026-12-26  
Input inspected locally: `Y Keyboard 2026.21.1(2).ipa` (188,948,504 bytes).  
This document records file structure and metadata only. It does not copy, decrypt, patch, or redistribute Yandex executable code or dictionary payloads.

## Findings

The IPA contains the following large keyboard assets:

| Asset | Exact uncompressed size | Role indicated by bundle/config |
|---|---:|---|
| `YK.appex/YKSuggest_YKSuggestDicts.bundle/main_ru` | 98,210,938 bytes | Russian suggestion/language-model bundle |
| `YK.appex/YKSuggest_YKSuggestDicts.bundle/main_en` | 26,371,598 bytes | English suggestion/language-model bundle |
| `Frameworks/YandexOffline.framework/YandexOffline` | 45,261,344 bytes | Yandex offline framework binary |

The dictionary bundle also contains `meta.json` with:
- dictionary version: `2024-10-28_21-11-00`
- Arcadia revision: `14790259`
- build description: iOS keyboard trunk build.

The first 32 bytes of each `main_ru` / `main_en` asset are a binary header. A JSON-like configuration follows, then binary payload. The configuration names internal resources such as `blacklist`, `trie`, `rules.bin`, and `neural_model`, with predictor settings. These are not plain Hunspell `.dic/.aff` files and cannot be substituted into the current prefix-index reader.

The extension also contains `TranslateCore_TranslateCore.bundle/default-conf.json` (204,254 bytes) and `downloading_dicts_configuration.json` (46,750 bytes). These are configuration/metadata files, not proof that the translation model weights are embedded in this IPA. The latter lists language dictionary packages and remote package URLs.

## Engineering consequence

1. The existing Deeper frequency-index loader expects JSON files named `ru_prefix_index.json` and `en_prefix_index.json`; it cannot read the Yandex `main_ru/main_en` format.
2. The Yandex offline framework is a separately signed third-party executable framework. It is not a source library or a documented public API that can be linked into Deeper as-is.
3. Deeper must independently implement the same user-facing workflow with redistributable local components: word completion, spelling, grammar correction, review/apply, clipboard, and offline translation.
4. The Yandex IPA remains a reference for feature inventory, asset scale, and behavior. No claim is made that the proprietary internals have been reproduced.

## Next implementation target

Replace the current 13.5M-parameter generic bilingual correction model with language-specific correction engines where practical. A strong current Russian candidate is Proofbird's GECToR ONNX model (`proofbird/gector-bert-ru`, Apache-2.0 model files, with a separately licensed OpenCorpora-derived verb table). It predicts token-level edits and exposes source ranges for review rather than silently rewriting text. An English candidate is `proofbird/gector-bert-en` (Apache-2.0); its published ONNX model is about 433 MB, so memory, bundle size, and quantization must be measured before adopting it.

A model is not accepted merely because its download succeeds. Required gates: pinned revision and license/NOTICE audit; repeatable RU/EN test corpus; no-regression checks on already-correct sentences; ONNX contract validation; measured IPA size; iOS extension memory/runtime test; then physical-device verification.
