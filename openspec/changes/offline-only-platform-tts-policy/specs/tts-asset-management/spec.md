# Spec Delta: tts-asset-management

## MODIFIED Requirements

### Requirement: Cross-platform writable TTS asset root resolution
The application SHALL resolve the TTS asset directory to the local repository `assets/vieneu` folder when it exists on a desktop development host, and otherwise to a writable `ApplicationSupportDirectory/vieneu` directory (or user-selected custom path) so mobile and packaged desktop builds never fail on host-only paths, and SHALL check the required assets for the platform-allowed active local engine (`ViPocketV1` FP16 on mobile; `VieNeuV3Turbo` or `ViPocketV1` FP32 on desktop).

#### Scenario: Resolving asset root on Android or packaged desktop
- **WHEN** the application starts on Android, iOS, or a packaged desktop machine where the dev repo `assets/vieneu` directory does not exist
- **THEN** the asset manager resolves the active asset root to `<ApplicationSupportDirectory>/vieneu` and checks the required files for the active local engine (`ViPocketV1` FP16 on mobile; `VieNeuV3Turbo` or `ViPocketV1` FP32 on desktop)

#### Scenario: Preserving dev repo asset root on desktop development machines
- **WHEN** the application runs on a desktop development host where the repository `assets/vieneu` directory already contains valid assets
- **THEN** the asset manager uses that existing directory without forcing a duplicate download

### Requirement: Resumable verified TTS asset download
The application SHALL download missing or invalid local TTS assets using the native Windows WinHTTP stack on Windows (Schannel TLS, Windows Certificate Store, system proxy) and standard HTTP elsewhere, with `User-Agent`, bounded retry + HTTP `Range` resume, SHA-256 verification, lock-resilient atomic rename, and throttled progress notifications. On desktop (`windows`, `linux`, `macos`), `VieNeuV3Turbo` assets SHALL include `vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, `voices/ngoc_huyen/ref_codes.txt`, and `voices/ngoc_huyen/speaker.emb.txt`, and `ViPocketV1` assets SHALL include `models/vipocket_tts_v1_fp32.onnx` alongside `g2p/sea_g2p.bin`. On mobile (`android`, `ios`), `ViPocketV1` assets SHALL include `models/vipocket_tts_v1_fp16.onnx` (`21,201,948` bytes, SHA-256 `3842a6720ca1b8c25627ed8d0dc0d66bbdedc4c1658ac8fadda8429dca762cee`) alongside `g2p/sea_g2p.bin`.

#### Scenario: Downloading missing assets on Windows via native Schannel TLS
- **WHEN** the user downloads `sea_g2p.bin`, `vipocket_tts_v1_fp32.onnx`, or `VieNeuV3Turbo` assets on Windows (including behind corporate/AV TLS proxies or Hugging Face / GitHub Release redirects)
- **THEN** the default HTTP client delegates TLS and proxy resolution to Windows WinHTTP so trusted Windows Certificate Store chains succeed without BoringSSL `CERTIFICATE_VERIFY_FAILED` errors

#### Scenario: Downloading missing assets with progress and checksum verification
- **WHEN** the user starts downloading a local TTS asset pack (`VieNeuV3Turbo` or `ViPocketV1` FP32 on desktop, or `ViPocketV1` FP16 on mobile)
- **THEN** each missing file downloads into a `.part` temporary file while reporting throttled aggregate bytes downloaded and total bytes, verifies its SHA-256 digest (when configured) and non-empty integrity, retries transient Windows file-lock errors during rename, and atomically moves to its target path before readiness checks mark the pack ready

#### Scenario: Downloading ViPocketV1 FP32 on desktop while reusing existing sea_g2p.bin
- **WHEN** the user triggers download for `ViPocketV1` on `windows`, `linux`, or `macos` and `g2p/sea_g2p.bin` is already verified on disk
- **THEN** `TtsAssetManager` downloads only `models/vipocket_tts_v1_fp32.onnx` into a `.part` temporary file, verifies its byte size and SHA-256 digest, and atomically moves it to its target path before `checkAssetsForEngine` marks `ViPocketV1` ready

#### Scenario: Downloading ViPocketV1 FP16 on mobile while reusing or fetching sea_g2p.bin
- **WHEN** the user triggers download for `ViPocketV1` on `android` or `ios`
- **THEN** `TtsAssetManager` downloads `models/vipocket_tts_v1_fp16.onnx` (and `g2p/sea_g2p.bin` if missing), verifies byte size and SHA-256 digests, and atomically moves them to their target paths

#### Scenario: Resuming or cancelling an interrupted download
- **WHEN** a download is interrupted by transient network loss or cancelled by the user
- **THEN** transient network failures perform bounded retries with HTTP `Range` resumption against `.part` bytes, user cancellation stops cleanly preserving `.part` bytes, and target asset files remain uncorrupted

### Requirement: Background TTS engine auto-initialization on app launch
The application SHALL operate strictly offline-only without any remote TTS provider mode; when the application launches and all required assets for the platform-resolved active `localTtsEngine` (`ViPocketV1` on mobile; `VieNeuV3Turbo` or `ViPocketV1` on desktop) are already present on disk, the application SHALL automatically initialize that local TTS engine in the background without blocking UI startup or auto-downloading missing assets.

#### Scenario: Auto-initializing TTS when local assets are ready
- **WHEN** the application starts on mobile or desktop and `checkAssetsForEngine` reports all required files ready for the platform-resolved `localTtsEngine`
- **THEN** the TTS engine initializes asynchronously in the background with that engine and persisted `ViPocketV1` `scales` so playback starts without waiting for manual initialization in the Engine tab

#### Scenario: Skipping auto-initialization when assets are missing
- **WHEN** the application starts and one or more required TTS assets for the active engine are missing on disk
- **THEN** the application does not start an automatic background download and leaves the engine uninitialized until the user triggers download

#### Scenario: Skipping auto-initialization when remote OpenAI mode is active
- **WHEN** the application starts with a legacy `ttsProviderMode` remote setting left in `AppSettings` from an older version
- **THEN** the application ignores the removed remote mode, resolves the platform-permitted local engine, and auto-initializes it only if its local assets are already ready on disk

## ADDED Requirements

### Requirement: Platform-scoped local engine policy and UI gating
The application SHALL enforce `ViPocketV1` as the sole local engine on mobile (`android`, `ios`) while allowing switching between `VieNeuV3Turbo` and `ViPocketV1` on desktop (`windows`, `linux`, `macos`), and SHALL hide `VieNeuV3Turbo` and compute backend controls on mobile.

#### Scenario: Mobile UI exposes only ViPocketV1
- **WHEN** `VoicesEngineScreen` is rendered on `android` or `ios`
- **THEN** only `ViPocket-TTS v1` and its `scales` controls are shown, while `VieNeu-TTS v3 Turbo` and CPU/GPU compute backend selectors are hidden

#### Scenario: Desktop UI exposes both VieNeuV3Turbo and ViPocketV1
- **WHEN** `VoicesEngineScreen` is rendered on `windows`, `linux`, or `macos`
- **THEN** the user can switch between `VieNeu-TTS v3 Turbo` and `ViPocket-TTS v1` and configure `ViPocketV1` `scales`

### Requirement: Legacy engine migration and ViPocket scales cache isolation
The application SHALL migrate legacy Kokoro, remote-provider, or mobile `vieNeuV3Turbo` persisted settings to `ViPocketV1`, persist `ViPocketV1` `scales` (`0.667`, `1.0`, `0.45` defaults) in `AppSettings`, and isolate `AudioCacheManager` keys by engine and active `scales`.

#### Scenario: Migrating legacy settings and enforcing mobile ViPocketV1 default
- **WHEN** `AppSettings` loads on mobile (`android` or `ios`) with a persisted `vieNeuV3Turbo`, legacy `kokoroViWeb`/`kokoroViLite`, or legacy `ttsProviderMode` remote setting
- **THEN** the repository resolves `localTtsEngine` to `LocalTtsEngineKind.viPocketV1` and ignores legacy remote provider settings without throwing an error

#### Scenario: Desktop ViPocket scales persistence and WAV cache isolation
- **WHEN** the user tunes `noise_scale`, `length_scale`, or `noise_scale_w` (or resets them to defaults) in `VoicesEngineScreen`
- **THEN** `AppSettings` persists the values, `AudioCacheManager` namespaces cached WAVs by active engine/scales, and playback utilities use the active engine sample rate (`48000` Hz for `VieNeuV3Turbo`, `24000` Hz for `ViPocketV1`)
