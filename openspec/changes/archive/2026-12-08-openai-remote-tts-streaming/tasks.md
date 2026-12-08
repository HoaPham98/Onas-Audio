# Tasks

## 1. Settings Persistence & Remote Configuration Models

- [x] 1.1 Define `TtsProviderMode` (`local`, `remoteOpenAi`), `RemoteTtsConfig`, `RemoteVoiceOption`, and remote `voiceId` namespace helper (`remote:<endpointHash>:<model>:<voice>`) in `apps/onas_app/lib/services/openai_remote_tts_client.dart`; verify via `dart analyze` (`BypassSandbox: true`).
- [x] 1.2 Extend `PersistedAppSettings` and `AudiobookRepository` in `apps/onas_app/lib/data/audiobook_repository.dart` to read and persist `ttsProviderMode`, `remoteBaseUrl`, `remoteApiKey`, `remoteModel`, `remoteVoice`, `remoteSampleRate` (default `24000`), `remoteCachedModelsJson`, and `remoteCachedVoicesJson` in `AppSettings`, and add Drift in-memory unit tests in `apps/onas_app/test/audiobook_repository_remote_settings_test.dart`; verify with `flutter test test/audiobook_repository_remote_settings_test.dart` and `dart analyze` (`BypassSandbox: true`).

## 2. OpenAI-Compatible HTTP Client & Atomic PCM WAV Writer

- [x] 2.1 Implement `OpenAiRemoteTtsClient` in `apps/onas_app/lib/services/openai_remote_tts_client.dart` using `WinHttpClient` on Windows and `http.Client` elsewhere (injectable for tests), covering Base URL normalization (`/v1/models`, `/v1/audio/voices` with `/v1/voices` fallback, `/v1/audio/speech` with `/v1/speech` fallback), optional Bearer auth, model/voice JSON parsing (`voices` & `data` arrays + `default` voice), sample-rate header/payload rules (omit `sample_rate` when `24000`), 2-byte `s16le` chunk alignment, and active stream cancellation.
- [x] 2.2 Implement `AtomicPcmWavWriter` in `apps/onas_app/lib/services/pcm_wav_writer.dart` writing 44-byte RIFF/WAVE mono 16-bit headers, streaming PCM chunks to `.wav.tmp`, appending `trailingPauseMs` zero-PCM frames, atomically renaming to `.wav`, and deleting `.wav.tmp` on abort/dispose.
- [x] 2.3 Add mocked `http.Client` unit tests in `apps/onas_app/test/openai_remote_tts_client_test.dart` and file tests in `apps/onas_app/test/pcm_wav_writer_test.dart` covering URL variants, fallback routes, auth omission/inclusion, 401/404/timeout errors, odd-byte PCM chunk alignment, and `.wav.tmp` cleanup on cancel; verify with `flutter test test/openai_remote_tts_client_test.dart test/pcm_wav_writer_test.dart` and `dart analyze` (`BypassSandbox: true`).

## 3. SoLoud Live PCM Buffer Streaming & Backend Routing

- [x] 3.1 Extend `AudioQueueItem` (or add `PcmAudioStreamSpec`) in `apps/onas_app/lib/services/audio_player_backend.dart` and implement `setBufferStream` (`BufferingType.preserved`, `BufferType.s16le`, `Channels.mono`), `addAudioDataStream` with 2-byte sample alignment, `setDataIsEnded`, `pitchShiftFilter.timeStretch` (`0.8x–2.0x`), pause/resume, real-time `PlaybackPositionSnapshot`, and clean cancel/dispose in `apps/onas_app/lib/services/soloud_player_backend.dart`.
- [x] 3.2 Update `SwitchableAudioPlayerBackend` in `apps/onas_app/lib/services/audio_player_backend.dart` to expose a remote-streaming routing flag (e.g., `setPreferSoLoudOverride(bool)`) that routes playback through `SoLoudPlayerBackend` when `TtsProviderMode.remoteOpenAi` is active without mutating the saved local `AudioPlayerEngine` setting.
- [x] 3.3 Add unit tests in `apps/onas_app/test/soloud_pcm_stream_backend_test.dart` (mocking/faking `SoLoud` bindings) verifying `setBufferStream`, odd-byte chunk alignment, speed scaling, pause/resume, `setDataIsEnded`, disposal on stop/seek, and `SwitchableAudioPlayerBackend` auto-routing; verify with `flutter test test/soloud_pcm_stream_backend_test.dart` and `dart analyze` (`BypassSandbox: true`).

## 4. Playback Coordinator, Scheduler, Cache & Pre-render Integration

- [x] 4.1 Update `SynthesisScheduler` in `apps/onas_app/lib/services/synthesis_scheduler.dart` to dispatch `synthesizeToWav` and `getOrSynthesizeUtterance` through `OpenAiRemoteTtsClient` + `AtomicPcmWavWriter` when `TtsProviderMode.remoteOpenAi` is active, aborting the active HTTP request on `cancelOwner` / preemption and recording remote `AudioCacheManager` entries without calling `onas-core` synthesis.
- [x] 4.2 Update `ChapterPlaybackCoordinator` (`apps/onas_app/lib/controllers/chapter_playback_coordinator.dart`) and `PreRenderQueueController` (`apps/onas_app/lib/controllers/prerender_queue_controller.dart`) to validate remote endpoint/model readiness on Play, live tee-stream the active uncached utterance into `SoLoudPlayerBackend` while writing `.wav` cache in parallel, run `N = 2` lookahead WAV prefetch and multi-chapter pre-render via the remote client, and use the namespaced remote `voiceId`.
- [x] 4.3 Update `TtsController` (`apps/onas_app/lib/controllers/tts_controller.dart`) and `PlayerController` (`apps/onas_app/lib/controllers/player_controller.dart`) to skip local VieNeu GGUF `autoInitializeIfReady()` when `ttsProviderMode == remoteOpenAi`, expose remote catalog discovery (`fetchRemoteCatalog`) + remote preview in `speak()`, and dynamically resolve provider-scoped voices and `effectiveVoiceId`.
- [x] 4.4 Add unit tests in `apps/onas_app/test/remote_playback_coordinator_test.dart` covering remote readiness error when Base URL/model missing, live tee-stream + parallel WAV cache recording, cached replay without network calls, skipping local `initEngine` when `remoteOpenAi` is active, and voice switch refresh; verify with `flutter test test/remote_playback_coordinator_test.dart` and `dart analyze` (`BypassSandbox: true`).

## 5. Voices & Engine UI, Player Voice Sheet, Wiring & Accessibility

- [x] 5.1 Update `apps/onas_app/lib/main.dart` to construct `OpenAiRemoteTtsClient`, restore `PersistedAppSettings` remote fields into `TtsController`, `PlayerController`, `SynthesisScheduler`, `PreRenderQueueController`, and `SwitchableAudioPlayerBackend`, and persist all remote setting changes.
- [x] 5.2 Update `VoicesEngineScreen` (`apps/onas_app/lib/screens/voices_engine_screen.dart`) and `PocHomeScreen` (`apps/onas_app/lib/screens/poc_home_screen.dart`) with a `TTS Provider` selector (`Local Offline` vs `Online (OpenAI API)`), Remote configuration card (Base URL, obscured optional API Key with visibility toggle, Sample Rate selector defaulting to `24000 Hz`, "Kiểm tra & Tải Model / Giọng" button with inline error/status feedback, Model & Voice selectors), and remote-compatible voice preview.
- [x] 5.3 Update `player_sheets.dart` (`apps/onas_app/lib/widgets/player_sheets.dart`) so the player voice picker dynamically renders discovered remote voices (with `label` subtitle/title) in Remote mode and `kOnasVoicePresets` in Local mode.
- [x] 5.4 Add responsive widget tests (desktop + mobile) in `apps/onas_app/test/remote_tts_ui_test.dart` covering provider toggle, URL/API key input, model/voice discovery rendering, error state, and player voice sheet switching, and run an accessibility audit with `flutter_a11y_agent` on updated screens; verify with `flutter test test/remote_tts_ui_test.dart` and `dart analyze` (`BypassSandbox: true`).

## 6. End-to-End Verification & Knowledge Log

- [x] 6.1 Run full `dart analyze` and `flutter test` suite in `apps/onas_app` (`BypassSandbox: true`), plus `cargo test` in `crates/onas-core` (sandboxed) to confirm zero regressions across Rust WAV utilities and Flutter components.
- [x] 6.2 Update `knowledge/log.md` with the verified OpenAI-compatible remote PCM streaming + `SoLoud` `setBufferStream` architectural decision and verification results.

## Workflow follow-up

- After implementation and review pass, run `/opsx-archive` to archive `openai-remote-tts-streaming` and sync delta specs into `openspec/specs/`.
