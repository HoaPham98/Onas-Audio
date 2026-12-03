---
type: Architecture Decision
title: Monorepo Architecture — Flutter + FRB v2 + onas-core
description: Monorepo layout and module boundaries for Onas offline audiobook app across desktop and mobile.
tags: [architecture, monorepo, flutter, rust, native-assets, epub]
timestamp: 2026-12-03T08:46:00+07:00
status: stable
---

# Monorepo Architecture: Flutter + FRB v2 + `onas-core`

## Context
Onas (*Sách Nói*) is an offline, on-device audiobook application where users upload EPUB files, manage a local library, and stream chapters using `VieNeu-TTS v3 Turbo` without network access.

## Monorepo Layout

```text
onas-audio/
├── knowledge/                  # OKF knowledge bundle
├── apps/
│   └── onas_app/               # Flutter app (Windows, macOS, Linux, Android, iOS)
│       ├── lib/                # UI, EPUB reader/parser (Isolate), local DB (drift/SQLite), FRB bindings
│       ├── hook/build.dart     # Dart Native Assets hook (FRB v2 + prebuilt libaudiocpp)
│       └── pubspec.yaml
├── crates/
│   └── onas-core/              # Pure stateless Rust TTS & audio engine (no DB/UI/EPUB coupling)
│       ├── src/
│       │   ├── ffi.rs          # C ABI bindings to libaudiocpp (ABI >= 0.5.0)
│       │   ├── g2p.rs          # sea-g2p-rs crate wrapper (sea_g2p.bin)
│       │   ├── tts_engine.rs   # Single-worker warm session manager
│       │   └── audio.rs        # Native PCM player (cpal + ringbuf) / WAV chunk writer
│       ├── build.rs            # Links libaudiocpp (dynamic on desktop/Android, static on iOS)
│       └── Cargo.toml          # crate-type = ["staticlib", "cdylib", "rlib"]
├── scripts/
│   └── fetch_assets.py         # Downloads Q8_0 GGUF, sea_g2p.bin, and PR #234 voices
└── openspec/                   # Spec-driven change history
```

## Key Architectural Boundaries

1. **`onas-core` is a stateless Speech & Audio Engine**:
   - `audiocpp_session` is **not thread-safe**; `onas-core` owns `audiocpp_registry`, `audiocpp_model`, and `audiocpp_session` on a dedicated single worker thread.
   - `onas-core` focuses strictly on what Rust/C++ excels at: `sea-g2p-rs` normalization/phonemization, `libaudiocpp` inference, and PCM/WAV output. It receives plain text + voice config over FFI, avoiding heavy DB/EPUB serialization across FFI.
2. **UI, EPUB Parsing, Local DB & OS Lifecycle live in Flutter (`apps/onas_app`)**:
   - **Local DB (`drift` / SQLite / ObjectBox)**: Lives in Dart for reactive `Stream`s, zero-FFI library queries, bookmarks, and playback progress updates.
   - **EPUB Import & Reader**: Parsed in a Dart `Isolate` on import and stored in the local Flutter DB so the UI can render chapters and highlight active sentences directly without FFI overhead.
   - **`flutter_rust_bridge` v2 (`--integration-backend native-assets`)**: Exposes typed async calls and Dart `Stream`s for synthesis progress and telemetry.
   - **Mobile Audio Lifecycle**: Background execution, notification controls, and lock-screen integration (`MPNowPlayingInfoCenter` / `MediaSessionService`) are handled via `audio_service` + `just_audio`.
3. **Audiobook Playback Modes (Low-Latency vs Seekable Cache)**:
   - *Direct PCM stream* (`cpal` + `ringbuf`): Achieves ~80–130 ms TTFA, ideal for immediate preview or desktop playback.
   - *Sentence/Paragraph WAV Cache + `just_audio`*: Rust synthesizes sentences at `RTF ~0.32–0.48` into cached audio segments; `just_audio` + `audio_service` handles seamless gapless playback, scrubbing/seeking, speed control, and lock-screen media controls without re-running TTS on replay.

## Related
- [[vieneu-v3-turbo-capi]]
- [[cicd-native-assets]]
