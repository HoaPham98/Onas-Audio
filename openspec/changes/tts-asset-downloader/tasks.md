# Tasks

## 1. Dependencies & Asset Manifest

- [x] 1.1 Ensure `http` and `crypto` dependencies are declared in `apps/onas_app/pubspec.yaml` and run `flutter pub get` (`BypassSandbox: true`).
- [x] 1.2 Compute SHA-256 digests and exact byte sizes of the 4 VieNeu-TTS v3 Turbo files in `assets/vieneu/` and define the configurable `TtsAssetManifest` (`ONAS_ASSET_BASE_URL` `--dart-define` override + default remote URLs) in `apps/onas_app/lib/services/tts_asset_manager.dart`.

## 2. `TtsAssetManager` Service & Unit Tests

- [x] 2.1 Implement `TtsAssetManager` in `apps/onas_app/lib/services/tts_asset_manager.dart` covering cross-platform `resolveAssetRoot()` (dev repo fallback vs `ApplicationSupportDirectory/vieneu`), streaming download to `.part`, HTTP `Range` resume, cancellation, SHA-256 verification, atomic rename, and `deleteDownloadedAssets()`.
- [x] 2.2 Add unit tests in `apps/onas_app/test/tts_asset_manager_test.dart` using mock `http.Client` and temp directories verifying full download, `Range` resume, SHA-256 mismatch rejection, cancellation, and `resolveAssetRoot()`, then verify `dart analyze` and `flutter test test/tts_asset_manager_test.dart` (`BypassSandbox: true`).

## 3. Playback Gating & Voices/Engine Download UI

- [x] 3.1 Wire `TtsAssetManager.resolveAssetRoot()` into `ChapterPlaybackCoordinator`, `TtsController`, and `PlayerController` (replacing direct `defaultAssetRoot()` assumption) and expose a clear `assetsMissing` / download-required state when Play is tapped before assets are present.
- [x] 3.2 Add download progress bar, size indicator (~240 MB), Download / Cancel / Retry / Delete actions, and optional custom mirror URL input to `apps/onas_app/lib/screens/voices_engine_screen.dart` (plus quick action from player error banner), and add widget tests in `apps/onas_app/test/responsive_shell_test.dart` or `tts_asset_manager_test.dart` (`dart analyze` + `flutter test`).

## 4. End-to-end Android & Desktop Verification

- [x] 4.1 Run `cargo test`, `dart analyze`, `flutter test`, and build/install `app-debug.apk` on Android (`R9TR70QMQTR`), then verify asset download (via remote or local LAN mirror `--dart-define=ONAS_ASSET_BASE_URL=...`) and Vietnamese TTS playback + Android notification controls end-to-end.
- [x] 4.2 Update `knowledge/log.md` with the `TtsAssetManager` architecture and verified Android asset download benchmark.
