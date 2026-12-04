# Design

## Context

See `proposal.md` for motivation. Currently, `ChapterPlaybackCoordinator._ensureInitialized()` and `TtsController` call `SpeechEngineService.defaultAssetRoot()`, which invokes Rust `onas_core::engine::default_asset_root()` (`CARGO_MANIFEST_DIR/../../assets/vieneu` or `./assets/vieneu`). On Android (`SM T505`), neither path exists, so `initEngine()` fails with `File not found`. Meanwhile, `path_provider` (`getApplicationSupportDirectory()`) is already available in `apps/onas_app` (via Drift/DB setup), and `SpeechEngineService.checkAssets(root)` already validates all 4 required files (`models/vieneu-v3-turbo-q8_0.gguf`, `g2p/sea_g2p.bin`, `voices/ngoc_huyen/ref_codes.txt`, `voices/ngoc_huyen/speaker.emb.txt`).

## Goals / Non-Goals

**Goals:**
- Resolve a valid writable asset root (`ApplicationSupportDirectory/vieneu`) on Android/iOS/packaged desktop without modifying `crates/onas-core` FFI or `audio.cpp` C ABI (`>= 0.5.0`).
- Stream downloads with `http.Client` (no large in-memory buffers for the 179 MB GGUF), support HTTP `Range` resume on `.part` files, verify SHA-256 digests (`package:crypto`), and atomically rename `.part` -> target file.
- Provide clean UI feedback in `VoicesEngineScreen` (total size ~240 MB, per-file/overall progress bar, Cancel, Retry, Delete/Clear) and a friendly missing-asset state in `PlayerController` when Play is pressed before download.

**Non-Goals:**
- Multi-voice catalog marketplace or server-side dynamic voice discovery (this change ships the single curated `VieNeu-TTS v3 Turbo + Ngọc Huyền` manifest, extensible later).
- Bundling 240 MB of assets inside the Android `.apk`/`.aab` (keeps APK small and Play-Store compliant).

## Decisions

1. **Pure-Dart `TtsAssetManager` in `apps/onas_app/lib/services/tts_asset_manager.dart`:**
   - *Rationale:* Dart `http.Client` streaming + `dart:io` `RandomAccessFile` + `package:crypto` `sha256` works identically across Android, iOS, Windows, macOS, and Linux, and is trivially unit-testable with mocked `http.Client` and temp directories.
   - *Alternative considered:* Implementing `reqwest` downloader inside `crates/onas-core` — rejected to keep `crates/onas-core` stateless and avoid adding TLS/HTTP dependencies to Rust native builds.

2. **Manifest-driven `TtsAssetDescriptor` list (configurable base URL / manifest):**
   - Each of the 4 files has `{id, relativePath, url, expectedBytes, sha256}`.
   - Default URLs point to the official VieNeu-TTS v3 Turbo / Ngọc Huyền release artifacts (configurable via `--dart-define=ONAS_ASSET_BASE_URL=...` or custom mirror in settings for offline/LAN testing).

3. **Asset root resolution order in Flutter:**
   1. User-persisted custom `assetRoot` in app settings (if set and non-empty).
   2. `SpeechEngineService.defaultAssetRoot()` **only if** `checkAssets(devRoot).allReady` is `true` (preserves zero-setup desktop dev workflow).
   3. `<ApplicationSupportDirectory>/vieneu` (created on demand).

## Risks / Trade-offs

- **[Risk] Remote URL availability or slow mobile network during 240 MB download** → Mitigation: Support HTTP `Range` resume on `.part` files, allow `--dart-define` / settings override URL for local LAN/mirror testing, and handle timeouts/cancellation gracefully.
- **[Risk] Insufficient device storage on Android** → Mitigation: Check/catch `FileSystemException` cleanly, preserve or clean `.part` on error, and surface actionable storage-full message in UI.
- **[Risk] User taps Play while download is in progress** → Mitigation: Gate `ChapterPlaybackCoordinator` / `PlayerController` with an explicit `assetsMissing` / `assetsDownloading` check before calling `initEngine()`.

## Open Questions

- Exact final hosting URLs & pinned SHA-256 hashes for the 4 files (`vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, `ref_codes.txt`, `speaker.emb.txt`) — can be computed from `assets/vieneu/` in the repo and paired with the HuggingFace / GitHub Release base URL during `/openspec-apply-change`.
