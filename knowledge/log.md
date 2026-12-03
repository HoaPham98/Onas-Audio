---
type: Provenance Log
title: Onas Audio Decision & Benchmark Log
description: Chronological log of architectural decisions, upstream PRs, and verified PoC measurements.
tags: [log, decisions, benchmarks, openspec]
timestamp: 2026-12-03T08:46:00+07:00
status: stable
---

# Decision & Provenance Log

## 2026-12-03 — Responsive UI/UX System Defined for Onas (`apps/onas_app`)
- **Decision**: Adopt *Warm Paper* Light (`#FFFBEB` bg, `#0F172A` text, `#D97706` accent) + *Low-Glare Slate* Dark (`#0F1419` bg, `#F1F5F9` text, `#F59E0B` accent) tokens with `Inter` UI + tabular numerals and adaptive `LayoutBuilder` breakpoints (`< 600dp`, `600–839dp`, `>= 840dp`) plus `MediaQuery.displayFeaturesOf` foldable hinge support and short-landscape (`height < 500dp`) reflow.
- **Reference**: [[ui-responsive-system]]

## 2026-12-03 — Flutter + FRB v2 (Native Assets) + `crates/onas-core` Windows Verification
- **Setup**: Removed Tauri PoC shell (`src/`, `src-tauri/`); extracted `crates/onas-core` (`flutter_rust_bridge = 2.13.0`) and created `apps/onas_app` (Flutter `3.47.7`, Dart `3.13.5`) with `hook/build.dart` bundling `onas_core.dll` and prebuilt `audiocpp.dll` (`DynamicLoadingBundled`).
- **Observed Results (`onas_app.exe`, 4 CPU threads, warm session)**:
  - Multi-sentence VI+EN+numbers paragraph: `TTFA = 141 ms`, `186 frames` (`14.90 s` audio), `elapsed = 4.76 s`, `RTF = 0.319`, `underruns = 0`.
  - Short sentence `"Xin chào."` (PR #234): `TTFA = 145 ms`, `11 frames` (`0.88 s` audio), `elapsed = 0.40 s`, `RTF = 0.457`, `underruns = 0`.
- **Automated Checks**: `cargo test -p onas-core` (`4 passed, 1 ignored`), `dart analyze` (0 issues), `flutter test` with `mockito` + `WidgetTester` (`4 passed`).

## 2026-12-03 — Thin Rust Core Boundary (DB & EPUB Moved to Flutter)
- **Decision**: Keep local database (`drift`/SQLite/ObjectBox) and EPUB parsing (Dart `Isolate`) inside `apps/onas_app` (Flutter/Dart) rather than `crates/onas-core`.
- **Rationale**: Eliminates unnecessary FFI serialization for library queries, reading progress updates, and chapter text/cover rendering, while leveraging Flutter's reactive DB ecosystem (`drift` streams). `crates/onas-core` stays a focused, stateless speech/audio engine (`sea-g2p-rs` + `libaudiocpp` + `cpal`/WAV).

## 2026-12-03 — Architecture Selection: Flutter + FRB v2 (Native Assets) + `onas-core` Monorepo
- **Decision**: Adopt a monorepo combining Flutter (`apps/onas_app`) with `flutter_rust_bridge` v2 (`Native Assets` via `hook/build.dart`) and a shared pure-Rust crate (`crates/onas-core`).
- **Rationale**: Single UI codebase across Windows, macOS, Linux, Android, and iOS; mature mobile audiobook ecosystem (`audio_service`, `just_audio`) for lock-screen controls and background playback; seamless bundling of Rust + prebuilt C/C++ libraries via Dart Native Assets.
- **Reference**: [[monorepo-flutter-rust]]

## 2026-12-02 — Windows PoC Verification (Tauri 2 + `libaudiocpp` + `sea-g2p-rs` + `cpal`)
- **Setup**: `vieneu-v3-turbo-q8_0.gguf` (179.2 MB), `sea_g2p.bin` (59.9 MB), Ngọc Huyền PR #234 voice (`63x16` `ref_codes.txt`, `192-d` `speaker.emb.txt`), CPU backend (`4 threads`), native WASAPI output (`48000 Hz, 2 ch`).
- **Observed Results (Interactive Windows App)**:
  - Warm session across 8 consecutive utterances: `TTFA = 79–125 ms`, `RTF = 0.324–0.359`, `underruns = 0`.
  - Short phrase `"Tư duy logic"`: `TTFA = 86–97 ms`, `13–14 frames` (`1.04–1.12 s`), `RTF = 0.324–0.335`, no repetition.
  - Long utterance (`15.23 s` audio): `TTFA = 125 ms`, `191 frames`, `elapsed = 4.94 s`, `RTF = 0.325`, `underruns = 0`.
- **Observed Results (Release Rust Benchmark `e2e_streaming_ngoc_huyen_pr234_benchmark`)**:
  - `"Hành lý."` (PR #234 regression case): `TTFA = 137.2 ms`, `11 frames` (`0.88 s`), `elapsed = 0.37 s`, `RTF = 0.419`.
  - Multi-sentence paragraph: `TTFA = 166.2 ms`, `81 frames` (`6.55 s`), `elapsed = 3.13 s`, `RTF = 0.478`.
- **Git Commits**:
  - `onas-audio`: `3fc20ad` (`feat: initial Tauri 2 VieNeu-TTS v3 Turbo streaming PoC`)
  - `audio.cpp` (`feat/vieneu-v3-turbo-streaming`): `a4177fee` (`capi: add audiocpp_stream_set_event_callback for push-based streaming`)

## 2026-12-02 — Ngọc Huyền (PR #234) Voice Asset Finding
- **Finding**: HuggingFace `pnnbao-ump/VieNeu-TTS-v3-Turbo/gguf/voices/ngoc_huyen/speaker.emb.txt` still held the legacy embedding (`[-0.58458799, 1.75575495, ...]`), whereas `pnnbao97/VieNeu-TTS` PR #234 (`34b1d4495aace58fd5caed6ca36146396129ec2d`, `src/vieneu/assets/voices_v3_turbo.json`, preset `"Ngọc Huyền"`) contains the recalculated 192-d embedding (`[-1.796121, 1.700035, -0.325249, ...]`) that fixes short-sentence repetition (issue #219).
- **Mitigation**: `scripts/fetch_assets.py` extracts `speaker.emb.txt` and `ref_codes.txt` directly from PR #234 and validates 192 finite floats and 16-column integer frames.
