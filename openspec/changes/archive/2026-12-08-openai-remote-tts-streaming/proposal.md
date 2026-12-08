# Proposal

## Why

Low-end mobile and desktop devices struggle to run local `VieNeu-TTS v3 Turbo` GGUF inference (`RTF >= 1.30`, ~240 MB model memory footprint) smoothly for real-time audiobook reading. Adding an optional OpenAI-compatible remote TTS provider with direct raw PCM streaming into `SoLoud` (`flutter_soloud`) lets weak devices offload inference to a user-configured server (`https://api.example.com`) while retaining Onas's offline WAV cache, chapter archive assembly, and pitch-preserving playback controls.

## What Changes

- **TTS Provider Mode (`Local Offline` vs `Remote OpenAI API`)**: Add a runtime-selectable TTS provider mode persisted in `AppSettings` (Drift/SQLite), skipping local GGUF engine auto-initialization on app launch when `remoteOpenAi` is active so weak devices avoid unnecessary memory/CPU load.
- **OpenAI-Compatible Remote TTS Client**: Add a cross-platform HTTP client (`win_http` on Windows, `http` elsewhere) supporting Base URL normalization, optional Bearer API key (`<api-key>`) stored in `AppSettings`, model discovery (`GET /v1/models`), voice discovery (`GET /v1/audio/voices` with `GET /v1/voices` fallback), and streaming raw PCM synthesis (`POST /v1/audio/speech` with `POST /v1/speech` fallback, `response_format: "pcm"`, `stream: true`).
- **SoLoud Live PCM Buffer Streaming**: Extend `SoLoudPlayerBackend` and `AudioPlayerBackend` to play live chunked `s16le` mono PCM streams via `flutter_soloud`'s `setBufferStream` (`BufferingType.preserved`), preserving `0.8x–2.0x` pitch-preserving `signalsmith-stretch` speed scaling, pause/resume, and real-time position tracking, and routing Remote mode playback through `SoLoud`.
- **Unified Tee-Streaming WAV Cache & Pre-render Parity**: Stream the active uncached utterance directly into `SoLoud` while tee-recording an atomic `.wav` cache file (with `trailing_pause_ms` silence) into `AudioCacheManager` under a namespaced remote `voiceId`, enabling identical lookahead prefetch (`N = 2`), `±15s` seek, chapter archive merging (`chapter.wav`), pinning, LRU eviction, and background multi-chapter pre-render.
- **Dynamic Remote Voices & Engine Configuration UI**: Update `VoicesEngineScreen`, `PlayerController`, `player_sheets.dart`, and `PocHomeBody` to configure Base URL, API key, sample rate (`24000 Hz` default), fetch/persist remote models and voices, and pick dynamic voices in both settings and the reader player.

## Capabilities

### New Capabilities
- `openai-remote-tts-streaming`: Remote OpenAI-compatible TTS provider mode, endpoint/auth persistence in `AppSettings`, `/v1/models` and `/v1/audio/voices` (`/v1/voices`) discovery, chunked raw PCM streaming client, and unified remote WAV tee-cache namespacing.

### Modified Capabilities
- `flutter-file-based-audio-player`: Add live chunked `s16le` PCM `BufferStream` playback (`BufferingType.preserved`, `signalsmith-stretch` speed control, pause/resume, position tracking) in `SoLoudPlayerBackend` and automatic SoLoud routing when Remote PCM streaming is active.
- `chapter-playback-coordinator`: Support provider-aware readiness checks, live tee-streaming of uncached remote utterances alongside `N = 2` WAV prefetch and pre-render queue parity, and dynamic provider-scoped voice selection in `PlayerController`.
- `tts-asset-management`: Skip background local VieNeu-TTS GGUF engine auto-initialization on app launch when the active TTS provider mode is `remoteOpenAi`.

## Impact

- **Knowledge Base & Architecture Alignment**: Aligns with [monorepo-flutter-rust.md](file:///d:/projects/onas-audio/knowledge/architecture/monorepo-flutter-rust.md) and [cicd-native-assets.md](file:///d:/projects/onas-audio/knowledge/devops/cicd-native-assets.md). Pure Flutter/Dart change inside `apps/onas_app/`; `crates/onas-core`, `hook/build.dart`, and the `audio.cpp` C ABI (`>= 0.5.0`) contracts are **unaffected**.
- **Dependencies**: Reuses existing packages in `apps/onas_app/pubspec.yaml` (`flutter_soloud ^5.4.3`, `http ^1.3.0`, `win_http ^0.2.3`, `crypto ^3.0.6`, `drift ^2.26.0`); no new native or pub dependencies required.
- **Affected Modules (`apps/onas_app/lib/`)**:
  - Services: `openai_remote_tts_client.dart` (new), `pcm_wav_writer.dart` (new), `audio_player_backend.dart`, `soloud_player_backend.dart`, `synthesis_scheduler.dart`
  - Data: `audiobook_repository.dart` (`AppSettings` keys & `PersistedAppSettings`)
  - Controllers: `tts_controller.dart`, `player_controller.dart`, `chapter_playback_coordinator.dart`, `prerender_queue_controller.dart`
  - UI & Wiring: `voices_engine_screen.dart`, `player_sheets.dart`, `poc_home_screen.dart`, `main.dart`
