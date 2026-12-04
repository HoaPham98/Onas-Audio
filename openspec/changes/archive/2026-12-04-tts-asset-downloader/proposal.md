# Proposal

## Why

Testing Onas on Android (`SM T505`) fails with `File not found` because `crates/onas-core` resolves `default_asset_root()` from `CARGO_MANIFEST_DIR` (`D:\projects\onas-audio\assets\vieneu` on the Windows dev host) or `./assets/vieneu`, and mobile builds do not bundle the ~240 MB VieNeu-TTS v3 Turbo assets (`vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, `ref_codes.txt`, `speaker.emb.txt`) inside the APK. Adding an on-device asset downloader and cross-platform asset-root resolver lets mobile and fresh desktop installs fetch, verify, and manage TTS models cleanly in writable app storage.

## What Changes

- Add an `AssetManagerService` (with injectable HTTP/filesystem contracts for unit testing) that resolves a writable `ApplicationSupportDirectory/vieneu` asset root on mobile/desktop when dev repo assets are absent, downloads the 4 required VieNeu-TTS v3 Turbo files with byte-level progress, cancellation, HTTP range resume, and SHA-256 verification, and writes atomically via `.part` temp files.
- Update `ChapterPlaybackCoordinator`, `TtsController`, and `PlayerController` to resolve the effective asset root (dev repo path if present, otherwise `ApplicationSupportDirectory/vieneu` or user-configured path) and surface a clear `assetsMissing` state rather than a raw native file-not-found error when assets are not yet downloaded.
- Add download progress, retry/cancel, storage size (~240 MB), and "Download Voices & Model" controls to `VoicesEngineScreen` (and an inline prompt/action when the user hits Play before assets are downloaded).

## Capabilities

### New Capabilities
- `tts-asset-management`: Cross-platform on-device TTS model, G2P dictionary, and voice-pack resolution, resumable download with SHA-256 verification, and user-facing asset status/download UI.

### Modified Capabilities
- None (no existing archived spec in `openspec/specs/` is modified).

## Impact

- **Affected code**: `apps/onas_app/pubspec.yaml` (e.g. `crypto` / `http` if not already present), `apps/onas_app/lib/services/tts_asset_manager.dart`, `apps/onas_app/lib/controllers/chapter_playback_coordinator.dart`, `apps/onas_app/lib/controllers/player_controller.dart`, `apps/onas_app/lib/controllers/tts_controller.dart`, `apps/onas_app/lib/screens/voices_engine_screen.dart`, and unit/widget tests in `apps/onas_app/test/`.
- **Architecture & C ABI**: Aligns with [monorepo-flutter-rust.md](file:///d:/projects/onas-audio/knowledge/architecture/monorepo-flutter-rust.md) and [vieneu-v3-turbo-capi.md](file:///d:/projects/onas-audio/knowledge/engine/vieneu-v3-turbo-capi.md); **no** changes to `crates/onas-core` FFI signatures or `audio.cpp` C ABI (`>= 0.5.0`).
