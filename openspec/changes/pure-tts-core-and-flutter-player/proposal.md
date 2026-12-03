# Proposal

## Why

`crates/onas-core` (`EngineManager` in `crates/onas-core/src/engine.rs`) currently mixes two distinct responsibilities: 1x TTS synthesis (`SynthWorker`) and native audio playback (`PlaybackWorker`, `cpal`, `ringbuf`, `wsola.rs`), sharing a single `EnginePhase` enum and exposing overlapping paths (`speak`, `speak_with_cache`, `play_wav_file`, `synthesize_to_wav`, `set_playback_speed`, `await_playback_idle`). That coupling prevents true Pause/Resume (pausing currently calls `stop()`, flushing the ring buffer and restarting from the start of the utterance), provides no real audio position clock for intra-utterance seeking, leaves assembled `chapter.wav` archives unplayed alongside duplicate utterance fragments on disk, and blocks reliable mobile background playback (since local `127.0.0.1` HTTP stream proxies are fragile under iOS suspend/socket reclamation and `AVPlayer` range probing). Because `VieNeu-TTS v3 Turbo` synthesizes at `RTF ~0.25-0.35` (~3x faster than real time), >99% of audiobook listening is already served from completed lookahead `.wav` files on disk, enabling a uniform, background-safe, 100% file-based Flutter player (`AudioSource.file`, zero HTTP proxy) while reducing `onas-core` strictly to 1x TTS and WAV utilities.

## What Changes

- **Pure 1x TTS `onas-core` (BREAKING Rust/FRB API cleanup)**:
  - Remove `cpal`, `ringbuf`, `crates/onas-core/src/audio.rs`, `crates/onas-core/src/wsola.rs`, `PlaybackWorker`, and all audio-playback APIs (`speak`, `speak_with_cache`, `play_wav_file`, `set_playback_speed`, `await_playback_idle`).
  - Keep `crates/onas-core` strictly as a single-worker warm 1x TTS synthesis and WAV utility engine exposing `default_asset_root`, `check_assets`, `get_status`, `init_engine`, `synthesize_to_wav` (with optional `trailing_pause_ms`), `cancel_synthesis`, `merge_chapter_wav`, `write_silence_wav`, `subscribe_status`, and `subscribe_metrics`.
  - Regenerate `flutter_rust_bridge` v2 Dart/Rust bindings.
- **Cross-Platform File-Based Flutter Audio Player**:
  - Add `just_audio`, `just_audio_media_kit` (`media_kit_libs_windows_audio`, `media_kit_libs_linux`), `audio_session`, and `flutter_soloud` (`>= 4.0.0`, backed by `signalsmith-stretch` + `pffft` SIMD for pitch-preserving `timeStretch()`) to `apps/onas_app/pubspec.yaml`.
  - Introduce a mockable `AudioPlayerBackend` contract with two file-based implementations (`JustAudioPlayerBackend` and `SoLoudPlayerBackend`) plus `SwitchableAudioPlayerBackend` using 100% local files (no `StreamAudioSource` or `127.0.0.1` HTTP proxy), gapless playlist queueing, true `pause()`/`resume()`, pitch-preserving playback speed (`0.8x-2.0x`), real-time `(segmentId, positionMs, durationMs)` stream, and `O(1)` millisecond seeking.
  - Persist the selected `AudioPlayerEngine` (`just_audio` | `soloud`) in `AppSettings` and expose a backend selector in `VoicesEngineScreen` for real-world A/B comparison.
- **Unified Playback & Cache Orchestration**:
  - Refactor `ChapterPlaybackCoordinator`, `AudioCacheManager`, `PlayerController`, and `TtsController` onto the unified file-based pipeline:
    - Bake utterance `pauseMs` as trailing silence into generated WAVs and enqueue reusable `silence_<ms>.wav` files for non-speakable `PauseSegment`s, eliminating `Future.delayed()` playback gaps.
    - Play directly from assembled `chapter.wav` archives when available, and delete redundant per-utterance WAV files and DB cache rows once `assembleChapterArchive` succeeds (preserving chapter pin state and LRU accounting).
    - Track real intra-utterance audio position plus a hybrid chapter timeline map (actual WAV durations + syllable/word estimates) for accurate `±15s` and scrubber seeking.
    - Route `TtsController` PoC/diagnostic voice preview through `synthesizeToWav` + `AudioPlayerBackend`.

## Capabilities

### New Capabilities
- `flutter-file-based-audio-player`: Cross-platform, mockable file-based Flutter audio player (`JustAudioPlayerBackend` via `just_audio` + `just_audio_media_kit` + `audio_session` and `SoLoudPlayerBackend` via `flutter_soloud >= 4.0.0` with `signalsmith-stretch`), runtime-selectable in Settings, with gapless dynamic playlists, true pause/resume, pitch-preserving speed (`0.8x-2.0x`), real position clock, and zero local HTTP proxy.
- `chapter-playback-orchestration`: Unified file-based chapter coordinator, bounded `N = 2` lookahead + next-chapter warmup appending into the live playlist, baked-silence gaps, chapter archive direct playback with fragment cleanup, hybrid timeline seeking, and diagnostic preview orchestration.

### Modified Capabilities
- `local-tts-streaming`: Remove native `cpal` playback, ring buffering, WSOLA speed control, and `speak`/`play_wav_file` APIs; focus `onas-core` exclusively on warm 1x TTS synthesis to atomic WAV (with optional `trailing_pause_ms`), `cancel_synthesis`, `merge_chapter_wav`, `write_silence_wav`, and synthesis telemetry.

## Impact

- **Authoritative OKF References**: Aligns with `knowledge/architecture/monorepo-flutter-rust.md`, `knowledge/engine/vieneu-v3-turbo-capi.md`, and `knowledge/devops/cicd-native-assets.md`.
- **Architecture & C ABI Impact**:
  - **Architecture boundary changes**: `crates/onas-core` becomes exclusively a stateless 1x TTS + WAV utility crate; all audio output, time-stretching, playlisting, and OS audio-session handling move to Flutter (`apps/onas_app`). `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/log.md` will be updated during apply.
  - **C ABI contract (`audio.cpp` >= 0.5.0) is NOT modified**, and `apps/onas_app/hook/build.dart` continues linking prebuilt `libaudiocpp` binaries without compiling C++ from source.
- **Affected Code & Dependencies**:
  - `crates/onas-core` (`Cargo.toml`, `src/api.rs`, `src/engine.rs`, `src/wav_cache.rs`, `src/lib.rs`, removing `src/audio.rs` and `src/wsola.rs`, regenerating `src/frb_generated.rs`).
  - `apps/onas_app` (`pubspec.yaml`, `lib/main.dart`, `lib/services/audio_player_backend.dart`, `lib/services/soloud_player_backend.dart`, `lib/services/speech_service.dart`, `lib/data/audiobook_repository.dart`, `lib/controllers/chapter_playback_coordinator.dart`, `lib/controllers/player_controller.dart`, `lib/controllers/tts_controller.dart`, `lib/data/audio_cache_manager.dart`, `lib/screens/poc_home_screen.dart`, `lib/screens/voices_engine_screen.dart`, FRB generated Dart bindings, and unit/widget tests).
  - Zero Drift DB `schemaVersion` bump required (reuses existing key-value `AppSettings` table for `audioPlayerEngine`).
  - Windows/Linux builds temporarily bundle both `media_kit_libs_windows_audio` / `media_kit_libs_linux` (`libmpv`) and `flutter_soloud` for A/B comparison; the non-selected package can be removed cleanly before production release.
  - Future `audio_service` lock-screen / CarPlay / Android Auto integration can wrap `JustAudioPlayerBackend` cleanly without altering `onas-core` or `ChapterPlaybackCoordinator`.
