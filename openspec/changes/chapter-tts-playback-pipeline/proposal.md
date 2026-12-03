# Proposal

## Why

Onas now imports real `.epub` books into Drift SQLite with TTS-safe `TtsUtterances` and has a fast in-process `VieNeu-TTS v3 Turbo` engine (`TTFA ~141 ms`, `RTF ~0.32`), but `PlayerController` and `ReaderScreen` are not yet connected to real audio playback. Users need seamless, low-latency audiobook playback that starts speaking immediately on first listen (including over Bluetooth/car audio), supports pitch-preserving `0.8x–2.0x` speed and `±15s` seeking, and tee-caches streamed PCM into per-chapter audio files so replays use zero TTS CPU.

## What Changes

- Extend `crates/onas-core` (`AudioPlayer` + FRB v2 API, with **no** changes to `audio.cpp` C ABI `0.5.0`) to support:
  - **Tee-Streaming PCM**: While streaming 80 ms frames immediately to `cpal` (`TTFA ~141 ms`), simultaneously write mono 16-bit 48 kHz PCM to a temporary `.tmp` -> atomic `.wav` cache file.
  - **Pure-Rust WSOLA Time-Stretching**: Pitch-preserving playback speed (`0.8x`–`2.0x`) applied cleanly in `onas-core` for both live TTS streaming and cached WAV playback without adding external C dependencies.
  - **Cached WAV Playback & Seeking**: Replay any cached utterance or merged chapter WAV starting at an exact millisecond offset (`startMs`) for instant `±15s` rewind/forward and zero-CPU replay.
  - **Chapter WAV Assembly**: Merge all utterance clips + `pauseMs` silence gaps into a single per-chapter WAV archive once 100% of a chapter's utterances are cached, removing temporary utterance fragments.
- Add Drift schema migration (`schemaVersion = 2`) with `ChapterAudioArchives` and `UtteranceAudioCache` tables, LRU cache quota management (`500 MB` default, `pinned` offline chapters protected), and automatic disk cleanup when a book is deleted.
- Build `ChapterPlaybackCoordinator` in `apps/onas_app` wiring `PlayerController`, `AudiobookRepository`, and `SpeechEngineService` for:
  - Auto-initializing the TTS engine on first Play, playing speakable utterances and timed `PauseSegment`s sequentially, and advancing across chapters automatically.
  - Highlighting the active sentence range `[firstSentenceOrder..lastSentenceOrder]` in `ReaderScreen` with smart auto-scroll that yields to manual scrolling and shows a `"Quay lại câu đang phát"` floating button.
  - Real countdown sleep timer including `"Hết chương hiện tại"` (*End of chapter*).

## Capabilities

### New Capabilities
- `chapter-playback-coordinator`: End-to-end audiobook playback orchestration across chapters and utterances, auto-engine init, timed pause segments, Reader highlight & smart auto-scroll, `±15s` seek, speed control, and real sleep timer (*End of chapter* + timed minutes).
- `tee-streaming-audio-cache`: Parallel tee-recording of streamed TTS PCM into atomic WAV cache files, pitch-preserving WSOLA speed (`0.8x–2.0x`), millisecond-accurate cached WAV playback, per-chapter WAV assembly with utterance timestamps, and Drift-managed LRU disk quota cleanup.

### Modified Capabilities
<!-- None: existing local-tts-streaming, flutter-native-assets-bridge, and drift-audiobook-library requirements remain intact; FRB bridge and Drift schema extend additively. -->

## Impact

- **OKF References**: [monorepo-flutter-rust.md](../../../knowledge/architecture/monorepo-flutter-rust.md), [vieneu-v3-turbo-capi.md](../../../knowledge/engine/vieneu-v3-turbo-capi.md), [ui-responsive-system.md](../../../knowledge/design/ui-responsive-system.md).
- **Architecture & C ABI**: **No** changes to `audio.cpp` or C ABI `0.5.0`. Additive pure-Rust DSP/WAV modules in `crates/onas-core` + regenerated `flutter_rust_bridge` bindings (`frb_codegen`). Drift `schemaVersion` bumps from `1` to `2` with additive `CREATE TABLE` migration.
- **Affected Code**: `crates/onas-core/src/` (`audio.rs`, `wsola.rs`, `wav_cache.rs`, `engine.rs`, `api.rs`), `apps/onas_app/lib/` (`services/speech_service.dart`, `data/onas_database.dart`, `data/audio_cache_manager.dart`, `controllers/player_controller.dart`, `screens/reader_screen.dart`, `widgets/player_sheets.dart`).
