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
Onas (*Sách Nói*) is a strictly offline, on-device audiobook application where users upload EPUB files, manage a local library, and synthesize/play chapters on-device without network TTS dependencies:
- **Mobile (`android`, `ios`)**: Runs **`ViPocket-TTS v1`** (`onnx/vipocket_tts_v1_fp16.onnx`, 24 kHz) via ONNX Runtime 1.22.0 (`load-dynamic` on Android; static `system` linking on iOS), without compiling or linking `third_party/audio.cpp`.
- **Desktop (`windows`, `linux`, `macos`)**: Runs both **`VieNeu-TTS v3 Turbo`** (`third_party/audio.cpp` Q8_0 GGUF, 48 kHz) and **`ViPocket-TTS v1`** (`onnx/vipocket_tts_v1_fp32.onnx`, 24 kHz).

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
│   └── onas-core/              # Pure stateless 1x Rust TTS & WAV engine (no DB/UI/EPUB/audio playback)
│       ├── src/
│       │   ├── api.rs          # FRB v2 entry points (init, synthesize_to_wav, cancel_synthesis, WAV utils)
│       │   ├── ffi.rs          # C ABI bindings to libaudiocpp (ABI >= 0.5.0)
│       │   ├── g2p.rs          # sea-g2p-rs crate wrapper (sea_g2p.bin)
│       │   ├── engine.rs       # Single-worker warm 1x TTS session manager
│       │   └── wav_cache.rs    # Atomic mono WAV writer, silence generator & chapter merger
│       ├── build.rs            # Links libaudiocpp (dynamic on desktop/Android, static on iOS)
│       └── Cargo.toml          # crate-type = ["staticlib", "cdylib", "rlib"]
├── scripts/
│   └── fetch_assets.py         # Downloads Q8_0 GGUF, sea_g2p.bin, and PR #234 voices
└── openspec/                   # Spec-driven change history
```

## Key Architectural Boundaries

1. **`onas-core` is a pure 1x TTS & WAV Utility Engine**:
   - `audiocpp_session` is **not thread-safe**; `onas-core` owns `audiocpp_registry`, `audiocpp_model`, and `audiocpp_session` on a dedicated single worker thread (`SynthWorker`).
   - `onas-core` focuses strictly on what Rust/C++ excels at: `sea-g2p-rs` normalization/phonemization, `libaudiocpp` 1x inference to atomic mono 16-bit WAV (with optional baked `trailing_pause_ms`), and pure-Rust WAV utilities (`merge_chapter_wav`, `write_silence_wav`). It owns zero audio output devices (`cpal`), ring buffers, or speed stretchers.
2. **UI, Audio Playback, EPUB Parsing, Local DB & OS Lifecycle live in Flutter (`apps/onas_app`)**:
   - **Local DB (`drift` / SQLite)**: Lives in Dart for reactive `Stream`s, zero-FFI library queries, bookmarks, audio cache index (`500 MB` LRU), and playback progress updates.
   - **EPUB Import & Reader**: Parsed in a Dart `Isolate` on import and stored in the local Flutter DB so the UI can render chapters and highlight active sentences directly without FFI overhead.
   - **`flutter_rust_bridge` v2 (`--integration-backend native-assets`)**: Exposes typed async calls and Dart `Stream`s for synthesis status and telemetry.
   - **Cross-Platform File-Based Audio Player (`AudioPlayerBackend` -> `SwitchableAudioPlayerBackend`)**:
     - Supports runtime A/B switching between `JustAudioPlayerBackend` (`just_audio` + `just_audio_media_kit` + `audio_session`, default) and `SoLoudPlayerBackend` (`flutter_soloud >= 5.4.3` using `signalsmith-stretch` `timeStretch` for `0.8x–2.0x` with `1.0x` passthrough).
     - Both backends operate over **100% local file paths** (zero `127.0.0.1` loopback HTTP proxy), with lazy engine initialization, true pause/resume, intra-segment seeking, and real position snapshots.
     - The active `AudioPlayerEngine` preference is persisted in `AppSettings` (`AudiobookRepository`) and switchable at runtime via `BACKEND PHÁT ÂM THANH` in `VoicesEngineScreen` (reflected in `PocHomeScreen`).
    - **Cross-Platform OS Media Controls & Background Session (`OnasAudioHandler` + `AudioSessionGuard`)**:
      - `OnasAudioHandler` (`audio_service 0.18.19` + `audio_service_mpris 0.2.1` on Android/iOS/macOS/Linux) and `SmtcWindowsBridge` (`smtc_windows 1.1.0` on Windows SMTC, avoiding `audio_service_win`'s MSVC 14.51 `/await` incompatibility) wrap `PlayerController` with audiobook controls (`-15s`, `Play/Pause`, `+15s`, `skipToPrevious`, `skipToNext`, `seekToChapterPositionMs`, `setSpeed`) and `1.5s`-drift throttled `PlaybackState`, working identically across `just_audio` and `SoLoud`.
      - `AudioSessionGuard` centralizes `interruptionEventStream` (speech-safe pause on `pause` & `duck` with guarded resume) and `becomingNoisyEventStream` (pause without auto-resume), with `handleInterruptions: false` inside `JustAudioPlayerBackend` to avoid duplicate listeners.
      - Platform manifests declare Android Foreground Service (`mediaPlayback`, `AudioServiceActivity`, `MediaButtonReceiver`, `FileProvider` `content://` cover URIs) and iOS `UIBackgroundModes: [audio]`.
3. **Audiobook Playback & Cache Flow (Zero-Proxy File Pipeline)**:
   - Because `VieNeu-TTS v3 Turbo` synthesizes at `RTF ~0.25–0.35`, `ChapterPlaybackCoordinator` keeps `N = 2` upcoming utterances (plus next-chapter utterance `0`) prefetched ahead of playback and appends them into the live `just_audio` playlist.
   - Utterance `pauseMs` is baked directly into generated WAVs and non-speakable pauses use reusable `silence_<ms>.wav` files (eliminating `Future.delayed` gaps).
   - Once a chapter completes 100%, `AudioCacheManager` merges fragments into a single `chapter.wav` archive (passing `pauseMs = 0` for speakable utterances to avoid double silence), deletes redundant utterance WAV files/DB rows, and replays/seeks directly from `chapter.wav`.

## Related
- [[vieneu-v3-turbo-capi]]
- [[cicd-native-assets]]
