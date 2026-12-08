# Design

## Context

See [proposal.md](proposal.md) for motivation and scope. Onas currently runs local on-device TTS via `crates/onas-core` (`libaudiocpp` C ABI `>= 0.5.0`, `vieneu_v3_turbo` Q8_0 GGUF) coordinated by `SynthesisScheduler` and `ChapterPlaybackCoordinator`, with file-based gapless playback through `SwitchableAudioPlayerBackend` (`JustAudioPlayerBackend` and `SoLoudPlayerBackend`) and 500 MB LRU WAV caching in `AudioCacheManager`.

Per [monorepo-flutter-rust.md](../../../knowledge/architecture/monorepo-flutter-rust.md) and [cicd-native-assets.md](../../../knowledge/devops/cicd-native-assets.md), native inference remains strictly optional for weak devices if audio playback and HTTP streaming stay inside `apps/onas_app`, leaving `crates/onas-core`, `hook/build.dart`, and C ABI contracts untouched.

## Goals / Non-Goals

**Goals:**
- Offload TTS synthesis to any OpenAI-compatible HTTP endpoint (`POST /v1/audio/speech` or `/v1/speech`, `GET /v1/models`, `GET /v1/audio/voices` or `/v1/voices`) with zero local GGUF memory usage when `TtsProviderMode.remoteOpenAi` is active.
- Stream raw `s16le` mono PCM chunks directly into `flutter_soloud`'s `setBufferStream` (`BufferingType.preserved`) for immediate playback while tee-recording `.wav.tmp -> .wav` into `AudioCacheManager` in parallel.
- Reuse existing `AudioCacheManager`, `mergeChapterWav`, `writeSilenceWav`, `±15s` seek, Reader highlighting, pinning, and `PreRenderQueueController` identically across local and remote modes.
- Keep all unit/widget tests 100% deterministic and offline-runnable via injectable `http.Client` and mocked `AudioPlayerBackend` / `SpeechEngineService`.

**Non-Goals:**
- Modifying `crates/onas-core`, `third_party/audio.cpp`, `hook/build.dart`, or the `audio.cpp` C ABI.
- Decoding compressed remote formats (`mp3`, `opus`, `aac`, `flac`) inside the live PCM tee-cache path (requests always use `response_format: "pcm"`).
- OS keychain/keystore encryption (`flutter_secure_storage`) for the API key; `AppSettings` in local Drift SQLite is used as decided.
- Adding remote ASR/transcription or multi-speaker dialogue switching per sentence.

## Architecture Overview

```text
+-----------------------------------------------------------------------------+
|                        VoicesEngineScreen & PlayerSheets                     |
|  - Provider toggle: Local Offline vs Remote OpenAI API                      |
|  - Remote config: Base URL, API Key (optional), Sample Rate (24kHz default) |
|  - Dynamic Model & Voice discovery + Preview                                |
+--------------------------------------+--------------------------------------+
                                       |
                                       v
+-----------------------------------------------------------------------------+
|            AudiobookRepository (AppSettings) & Controllers                  |
|  - TtsController: skips local auto-init when provider == remoteOpenAi       |
|  - PlayerController: dynamic voice list + effectiveVoiceId resolution       |
|  - SwitchableAudioPlayerBackend: auto-routes to SoLoud in remote mode       |
+--------------------------------------+--------------------------------------+
                                       |
          +----------------------------+----------------------------+
          | (1) Active uncached utterance                           | (2) Prefetch (N=2) & PreRenderQueue
          v                                                         v
+-----------------------------------+               +-----------------------------------+
|      ChapterPlaybackCoordinator   |               |       SynthesisScheduler          |
|  - Starts live PCM stream queue   |               |  - Serializes remote/local jobs   |
|  - Appends cached WAVs gaplessly  |               |  - Deduplicates & preempts low    |
+-----------------+-----------------+               +-----------------+-----------------+
                  |                                                   |
                  v                                                   v
+-----------------------------------+               +-----------------------------------+
|       OpenAiRemoteTtsClient       |               |         AtomicPcmWavWriter        |
|  - WinHttpClient (Win) / http     |               |  - 44B RIFF header + PCM s16le    |
|  - URL norm + /v1/speech fallback |               |  - trailing_pause_ms zero-PCM     |
|  - 2-byte s16le chunk aligner     +-------------->|  - .wav.tmp -> atomic .wav rename |
+-----------------+-----------------+  tee chunks   +-----------------+-----------------+
                  |                                                   |
                  v                                                   v
+-----------------------------------+               +-----------------------------------+
|       SoLoudPlayerBackend         |               |        AudioCacheManager          |
|  - setBufferStream(preserved)     |               |  - Key: remote:<hash>:<m>:<voice> |
|  - addAudioDataStream + Ended     |               |  - Chapter merge (24kHz auto)     |
|  - signalsmith-stretch 0.8x-2.0x  |               |  - Pinning + 500 MB LRU eviction  |
+-----------------------------------+               +-----------------------------------+
```

## Decisions

### 1. `AppSettings` Schema & Remote Namespace Keys
- **Decision**: Store `TtsProviderMode` (`local` | `remoteOpenAi`), `remoteBaseUrl`, `remoteApiKey`, `remoteModel`, `remoteVoice`, `remoteSampleRate` (default `24000`), `remoteCachedModelsJson`, and `remoteCachedVoicesJson` in existing `AppSettings` key-value rows (`AudiobookRepository`), without bumping Drift `schemaVersion`.
- **Rationale**: Zero database migration risk and matches all existing settings (`themeMode`, `audioPlayerEngine`, `ttsComputeBackend`).
- **Voice Cache Namespacing**: Remote cache entries use `voiceId = "remote:<shortSha256(normalizedBaseUrl)>:<model>:<voice>"` (sanitized via `AudioCacheManager._safeTag`). Switching endpoint, model, or voice isolates caches cleanly while sharing the 500 MB LRU pool.
- **Alternative Considered**: Adding `flutter_secure_storage` for `remoteApiKey`. Rejected to avoid extra native platform dependencies and user explicitly confirmed `AppSettings` persistence.

### 2. Endpoint URL Normalization & OpenAI Compatibility
- **Decision**: Accept a single `baseUrl` string and normalize trailing slashes and optional path suffixes:
  - Input `https://api.example.com` or `https://api.example.com/v1` -> models `GET <origin>/v1/models`, voices `GET <origin>/v1/audio/voices` (fallback `GET <origin>/v1/voices` on HTTP 404/405), speech `POST <origin>/v1/audio/speech` (fallback `POST <origin>/v1/speech` on HTTP 404/405).
  - Input ending in `/v1/audio/speech` or `/v1/speech` -> use pasted URL directly for speech and derive `<origin>` for `/v1/models` and `/v1/audio/voices` (`/v1/voices`).
- **Payload & Headers**:
  - Send `Authorization: Bearer <apiKey>` only when `apiKey.trim().isNotEmpty`.
  - Speech JSON body: `{"model": ..., "input": ..., "voice": ..., "response_format": "pcm", "stream": true, "stream_format": "audio", "speed": 1.0}`. Omit `sample_rate` when equal to default `24000` so strict OpenAI servers do not reject unknown fields; include `"sample_rate": <rate>` only when the user configures a non-24000 rate.
  - Parse `X-Sample-Rate` or `Content-Type: ...; rate=<hz>` response headers if present, falling back to configured `remoteSampleRate` (`24000`).
  - Reuse the `WinHttpClient` (Windows Schannel TLS + system proxy) / `http.Client` factory pattern from `TtsAssetManager`, injectable for unit tests.

### 3. SoLoud `BufferingType.preserved` vs `BufferingType.released`
- **Decision**: Use `SoLoud.setBufferStream` with `bufferingType: BufferingType.preserved`, `format: BufferType.s16le`, `channels: Channels.mono`, `bufferingTimeNeeds: 0.25`.
- **Rationale**: In `flutter_soloud ^5.4.3`, `BufferingType.released` always reports `getPosition(handle) == 0` and disallows intra-utterance seeking, whereas `BufferingType.preserved` retains accurate `getPosition(handle)` for Reader sentence sync, pause/resume, and `±15s` seeking. Because Onas streams per utterance (typically 5–15 seconds, ~240–720 KB at 24 kHz mono) and `SoLoudPlayerBackend` disposes each source upon completion/stop, peak RAM stays under a few megabytes.
- **2-Byte Sample Alignment**: HTTP chunk boundaries can split a 16-bit sample across two chunks. Both `OpenAiRemoteTtsClient` (stream transformer) and `SoLoudPlayerBackend` enforce even-byte `Uint8List` slices by carrying over a 1-byte remainder to the next chunk before `addAudioDataStream` and WAV writes.
- **Speed Control (`0.8x–2.0x`)**: Requests always pass `speed: 1.0` to the server and apply `pitchShiftFilter.timeStretch(handle, speed)` locally in SoLoud, matching `flutter-file-based-audio-player` and keeping cached `.wav` files reusable across speed changes.

### 4. Tee-Streaming Playback vs Lookahead / Pre-render Pipeline
- **Decision**: Extend `AudioQueueItem` (or add a sealed/optional `pcmStreamSpec` on `AudioQueueItem`) so `AudioPlayerBackend` supports both file-backed items (`filePath`) and live stream-backed items (`Stream<Uint8List>`, `sampleRate`, `onStreamComplete`/`onStreamError`).
  - **Active uncached utterance (Path B start)**: `ChapterPlaybackCoordinator` opens a single `OpenAiRemoteTtsClient.streamSpeechPcm(...)` broadcast/tee pipeline. Chunks feed `SoLoudPlayerBackend` immediately while `AtomicPcmWavWriter` writes 44-byte RIFF/WAVE header + PCM + `trailingPauseMs` zero-PCM to `.wav.tmp`. On normal stream end, `AtomicPcmWavWriter.finalize()` renames to `.wav`, records the row in `AudioCacheManager`, and updates `_utteranceDurationsMs[startIdx]` from actual PCM duration.
  - **Lookahead (`N = 2`) & `PreRenderQueueController`**: Run through `SynthesisScheduler` (serializing HTTP synthesis jobs or allowing bounded foreground priority over background pre-render, with immediate HTTP abort on `cancelOwner`), streaming HTTP PCM straight into `AtomicPcmWavWriter` -> `AudioCacheManager` -> `appendQueueItem(filePath)`.
  - **Chapter Merge Compatibility**: `crates/onas-core/src/wav_cache.rs` (`merge_chapter_wav`) already auto-detects the sample rate of the first WAV segment (24 kHz for remote, 48 kHz for local) and writes a valid `chapter.wav` archive without any Rust changes.
  - **Alternative Considered**: Waiting for the entire remote utterance HTTP download to finish to `.wav` before calling `SoLoud.loadFile`. Rejected because cold-start or long utterances would delay first audio needlessly instead of playing as chunks arrive.

### 5. Backend Auto-Routing & Local Engine Memory Guard
- **Decision**:
  - `SwitchableAudioPlayerBackend` tracks whether remote PCM mode is active (or `PlayerController` / `TtsController` switches runtime routing to `SoLoudPlayerBackend` when `ttsProviderMode == remoteOpenAi`, without overwriting the user's persisted offline `audioPlayerEngine` setting).
  - `TtsController.autoInitializeIfReady()` checks `providerMode == TtsProviderMode.local` before calling `initializeEngine`, guaranteeing zero local GGUF allocation on startup in Remote mode.

## Module & File Map (`apps/onas_app`)

- `lib/services/openai_remote_tts_client.dart` (new): `TtsProviderMode`, `RemoteTtsConfig`, `RemoteVoiceOption`, `RemoteSpeechStream`, URL normalizer, WinHTTP/http client, `/v1/models`, `/v1/audio/voices` (`/v1/voices`), streaming `/v1/audio/speech` (`/v1/speech`), 2-byte aligner, exception types (`RemoteTtsAuthException`, `RemoteTtsException`).
- `lib/services/pcm_wav_writer.dart` (new): Pure-Dart `AtomicPcmWavWriter` writing mono 16-bit PCM WAV (`.wav.tmp` -> atomic rename, trailing silence padding, clean `.tmp` deletion on abort/dispose).
- `lib/services/audio_player_backend.dart` & `lib/services/soloud_player_backend.dart`: `PcmAudioStreamSpec` on `AudioQueueItem`, `SoLoudPlayerBackend` `setBufferStream` lifecycle (`addAudioDataStream`, `setDataIsEnded`, `pitchShiftFilter`, pause/resume, poll timer, cancellation/disposal), `SwitchableAudioPlayerBackend` remote SoLoud routing.
- `lib/data/audiobook_repository.dart`: `PersistedAppSettings` fields and `AppSettings` read/write methods for provider mode and remote config/caches.
- `lib/services/synthesis_scheduler.dart`, `lib/controllers/chapter_playback_coordinator.dart`, `lib/controllers/prerender_queue_controller.dart`: Remote readiness check, tee-streaming first uncached utterance, remote WAV synthesis path for lookahead/pre-render, cancellation of active HTTP streams.
- `lib/controllers/tts_controller.dart` & `lib/controllers/player_controller.dart`: Provider state, endpoint discovery (`fetchRemoteCatalog`), skip local auto-init in Remote mode, dynamic voice list & `effectiveVoiceId`, remote voice preview in `speak()`.
- `lib/screens/voices_engine_screen.dart`, `lib/screens/poc_home_screen.dart`, `lib/widgets/player_sheets.dart`, `lib/main.dart`: Provider toggle UI, Remote config card, dynamic voice picker sheet, dependency wiring.

## Risks / Trade-offs

- **[Sample rate mismatch]** Remote servers returning a sample rate other than 24,000 Hz without `X-Sample-Rate` would play at wrong pitch/speed → **Mitigation**: Default to 24,000 Hz (OpenAI & VieNeu server default), parse `X-Sample-Rate` / `Content-Type` `rate=` header when present, and expose a sample rate dropdown in Remote settings.
- **[Serverless cold-start latency]** Remote serverless endpoints (e.g., Modal) may take 5–8 seconds TTFA on cold start → **Mitigation**: Show buffering indicator cleanly, preserve `N = 2` lookahead WAV prefetch so subsequent utterances are already cached before the active utterance ends, and reuse `PreRenderQueueController` for offline chapter preparation.
- **[Stream truncation on network drop]** Mid-utterance socket drop could leave corrupt audio in cache → **Mitigation**: Only finalize `.wav.tmp -> .wav` and call `recordUtteranceCache` on clean HTTP stream completion; on error or cancellation, delete `.wav.tmp` and surface a clear playback error.
- **[SoLoud stream buffer underrun]** Slow network chunks could stall playback → **Mitigation**: Use `bufferingTimeNeeds: 0.25` (250 ms) with `BufferingType.preserved` so SoLoud auto-pauses and resumes cleanly without crackling, and only report completion after both `isStreamEnded` and voice handle invalidation.
- **[Plaintext API key in SQLite]** Storing `remoteApiKey` in `AppSettings` is unencrypted on disk → **Mitigation**: Accepted per user decision for simplicity across desktop/mobile; mask input in UI with an obscured `TextField` and never log the key.
