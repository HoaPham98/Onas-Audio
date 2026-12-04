# tts-asset-management Specification

## Purpose
TBD - created by archiving change tts-asset-downloader. Update Purpose after archive.

## Requirements

### Requirement: Cross-platform writable TTS asset root resolution
The application SHALL resolve the TTS asset directory to the local repository `assets/vieneu` folder when it exists on a desktop development host, and otherwise to a writable `ApplicationSupportDirectory/vieneu` directory (or user-selected custom path) so mobile and packaged desktop builds never fail on host-only paths.

#### Scenario: Resolving asset root on Android or packaged desktop
- **WHEN** the application starts on Android, iOS, or a packaged desktop machine where the dev repo `assets/vieneu` directory does not exist
- **THEN** the asset manager resolves the active asset root to `<ApplicationSupportDirectory>/vieneu` and checks all 4 required VieNeu-TTS v3 Turbo files there

#### Scenario: Preserving dev repo asset root on desktop development machines
- **WHEN** the application runs on a development host where the repository `assets/vieneu` directory already contains valid assets
- **THEN** the asset manager uses that existing directory without forcing a duplicate ~240 MB download

### Requirement: Resumable verified TTS asset download
The application SHALL download missing or invalid VieNeu-TTS v3 Turbo assets (`vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, `voices/ngoc_huyen/ref_codes.txt`, `voices/ngoc_huyen/speaker.emb.txt`) with real-time progress, cancellation, HTTP range resume, SHA-256 verification, and atomic rename so partial files never mark assets as ready.

#### Scenario: Downloading missing assets with progress and checksum verification
- **WHEN** the user starts downloading the VieNeu-TTS v3 Turbo asset pack
- **THEN** each missing file downloads into a `.part` temporary file while reporting aggregate bytes downloaded and total bytes, verifies its SHA-256 digest (when configured) and non-empty integrity, and atomically moves to its target path before `checkAssets` marks the pack ready

#### Scenario: Resuming or cancelling an interrupted download
- **WHEN** a download is interrupted by network loss or cancelled by the user
- **THEN** partial `.part` bytes are preserved for HTTP `Range` resumption on retry (or cleaned up on explicit reset), and the engine remains uninitialized without corrupting target asset files

### Requirement: Asset readiness gating and Voices & Engine download UI
The application SHALL surface missing-asset status and one-tap download, cancel, retry, and delete/re-verify controls in `VoicesEngineScreen` and prevent cryptic native file-not-found errors when playback is requested before assets exist.

#### Scenario: Requesting playback when TTS assets are not yet downloaded
- **WHEN** the user taps Play on a chapter before the required TTS assets are present on disk
- **THEN** the player reports a clear localized missing-asset prompt with a direct action to download the voice/model pack instead of failing with a raw native `File not found` error

### Requirement: Background TTS engine auto-initialization on app launch
When the application launches and all required VieNeu-TTS v3 Turbo assets are already present on disk, the application SHALL automatically initialize the local TTS engine in the background without blocking UI startup or auto-downloading missing assets.

#### Scenario: Auto-initializing TTS when local assets are ready
- **WHEN** the application starts on mobile or desktop and `checkAssets` reports all 4 required files ready
- **THEN** the TTS engine initializes asynchronously in the background so playback starts without waiting for manual initialization in the Engine tab

#### Scenario: Skipping auto-initialization when assets are missing
- **WHEN** the application starts and one or more required TTS assets are missing on disk
- **THEN** the application does not start an automatic background download and leaves the engine uninitialized until the user triggers download
