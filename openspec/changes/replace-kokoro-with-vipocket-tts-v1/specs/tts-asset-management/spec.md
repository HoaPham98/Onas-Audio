# tts-asset-management Delta Specification

## MODIFIED Requirements

### Requirement: Resumable verified TTS asset download
The application SHALL download missing or invalid local TTS assets using the native Windows WinHTTP stack on Windows (Schannel TLS, Windows Certificate Store, system proxy) and standard HTTP elsewhere, with `User-Agent`, bounded retry + HTTP `Range` resume, SHA-256 verification, lock-resilient atomic rename, and throttled progress notifications. For `VieNeuV3Turbo`, this includes `vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, `voices/ngoc_huyen/ref_codes.txt`, and `voices/ngoc_huyen/speaker.emb.txt`; for `ViPocketV1`, this includes `vipocket_tts_v1_fp16.onnx` (`21,201,948` bytes, SHA-256 `3842a6720ca1b8c25627ed8d0dc0d66bbdedc4c1658ac8fadda8429dca762cee`) alongside the shared `g2p/sea_g2p.bin`.

#### Scenario: Downloading missing assets on Windows via native Schannel TLS
- **WHEN** the user downloads `sea_g2p.bin`, `vipocket_tts_v1_fp16.onnx`, or other assets on Windows (including behind corporate/AV TLS proxies or Hugging Face / GitHub Release redirects)
- **THEN** the default HTTP client delegates TLS and proxy resolution to Windows WinHTTP so trusted Windows Certificate Store chains succeed without BoringSSL `CERTIFICATE_VERIFY_FAILED` errors

#### Scenario: Downloading ViPocketV1 assets while reusing existing sea_g2p.bin
- **WHEN** the user triggers download for `ViPocketV1` and `g2p/sea_g2p.bin` is already verified on disk
- **THEN** `TtsAssetManager` downloads only `vipocket_tts_v1_fp16.onnx` into a `.part` temporary file, verifies its byte size and SHA-256 digest, and atomically moves it to its target path before `checkAssetsForEngine` marks `ViPocketV1` ready

#### Scenario: Downloading missing assets with progress and checksum verification
- **WHEN** the user starts downloading a local TTS asset pack
- **THEN** each missing file downloads into a `.part` temporary file while reporting throttled aggregate bytes downloaded and total bytes, verifies its SHA-256 digest (when configured) and non-empty integrity, retries transient Windows file-lock errors during rename, and atomically moves to its target path before readiness checks mark the pack ready

#### Scenario: Resuming or cancelling an interrupted download
- **WHEN** a download is interrupted by transient network loss or cancelled by the user
- **THEN** transient network failures perform bounded retries with HTTP `Range` resumption against `.part` bytes, user cancellation stops cleanly preserving `.part` bytes, and target asset files remain uncorrupted

### Requirement: Background TTS engine auto-initialization on app launch
When the application launches with `TtsProviderMode.local` active and all required assets for the persisted `localTtsEngine` (`VieNeuV3Turbo` or `ViPocketV1`) are already present on disk, the application SHALL automatically initialize that local TTS engine in the background without blocking UI startup or auto-downloading missing assets; when `TtsProviderMode.remoteOpenAi` is active, the application SHALL skip automatic local TTS engine initialization on launch to conserve device memory.

#### Scenario: Auto-initializing TTS when local assets are ready
- **WHEN** the application starts on mobile or desktop in `local` provider mode and `checkAssetsForEngine` reports all required files ready for the persisted `localTtsEngine`
- **THEN** the TTS engine initializes asynchronously in the background with the persisted engine and `ViPocketV1` `scales` so playback starts without waiting for manual initialization in the Engine tab

#### Scenario: Skipping auto-initialization when assets are missing
- **WHEN** the application starts in `local` provider mode and one or more required TTS assets for the active engine are missing on disk
- **THEN** the application does not start an automatic background download and leaves the engine uninitialized until the user triggers download

#### Scenario: Skipping auto-initialization when remote OpenAI mode is active
- **WHEN** the application starts with `TtsProviderMode.remoteOpenAi` persisted in `AppSettings`, even if local TTS assets are present on disk
- **THEN** the application does not initialize `onas-core` or load local model weights into memory during startup

## ADDED Requirements

### Requirement: Local engine selection, ViPocket scales configuration, and WAV cache isolation
The application SHALL allow switching between `VieNeuV3Turbo` and `ViPocketV1` in `VoicesEngineScreen` on Windows and Android, persist `localTtsEngine` and `ViPocketV1` `scales` (`0.667`, `1.0`, `0.45` default) in `AppSettings`, migrate legacy Kokoro settings safely, isolate `AudioCacheManager` keys by engine and active `scales`, and pass the active `sampleRate` to WAV utilities.

#### Scenario: Migrating legacy Kokoro settings on load
- **WHEN** `AppSettings` loads from SQLite with a legacy `localTtsEngine` value (`kokoroViWeb` or `kokoroViLite`)
- **THEN** the repository migrates it safely to `LocalTtsEngineKind.viPocketV1` without throwing an enum lookup error

#### Scenario: Configuring ViPocket scales in UI and isolating WAV cache
- **WHEN** the user adjusts `noise_scale`, `length_scale`, or `noise_scale_w` in `VoicesEngineScreen` (or resets them to defaults)
- **THEN** `AppSettings` persists the updated values, subsequent `ViPocketV1` synthesis requests use them, and `AudioCacheManager` namespaces the cache key so re-synthesized chapters do not collide with prior `VieNeuV3Turbo` or differently-scaled `ViPocketV1` WAV files
