---
type: Provenance Log
title: Onas Audio Decision & Benchmark Log
description: Chronological log of architectural decisions, upstream PRs, and verified PoC measurements.
tags: [log, decisions, benchmarks, openspec]
timestamp: 2026-12-03T08:46:00+07:00
status: stable
---

# Decision & Provenance Log

## 2026-12-08 — Hybrid Time-Budgeted Lookahead Prefetch (`hybrid-time-budget-prefetch`)
- **Hybrid Lookahead Window**: Replaced fixed `N = 2` / `N = 4` utterance-count lookahead with `PrefetchBudget` (`targetRealSeconds`, `minUtterances`, `maxUtterances`) in `EngineTelemetryTracker.effectivePrefetchBudget` (`18s / [2, 6]` remote OpenAI, `20s / [2, 6]` normal/alwaysStream local, `40s / [4, 8]` deep-buffer `0.85 <= avgRTF < 1.30` under `Auto`).
- **Speed-Aware Accumulation & Wake-Up**: Updated `ChapterPlaybackCoordinator._findNextUncachedLookaheadTarget` to accumulate cached WAV `durationMs` and non-speakable `pauseMs` scaled by `_speed` (`accumulatedAudioMs / _speed`), clamping speakable lookahead within `[minUtterances, maxUtterances]`, and waking `_triggerPrefetchPump` in `setSpeed` whenever playback speed increases.
- **Verified Checks**: `cargo test` (`9 passed, 0 failed`), `dart analyze` (`0 errors, 0 warnings`), and `flutter test` (`ONAS_SKIP_NATIVE_BUILD=1`, `124 passed, 0 failed`).
- **Reference**: [[monorepo-flutter-rust]], [[vieneu-v3-turbo-capi]]

## 2026-12-07 — Player Actual Duration Progress Sync & Android Release Keystore (`fix-progress-bar-and-android-signing`)
- **Actual Chapter Duration Sync**: Added `onDurationSecondsChanged` callback in `ChapterPlaybackCoordinator` (`_totalTimelineMs()` / archive `durationMs`) wired to `PlayerController.chapterDurationSeconds` (`_chapterDurationSecondsOverride`, reset on chapter/book change) so `MiniPlayerBar` and `FullPlayerView` progress bars reach 100% accurately when actual TTS duration differs from EPUB word-count estimates; replaced fixed `220px` width on `fullPlayerPrerenderProgress` with `ConstrainedBox(maxWidth: 320)`.
- **Android Release Signing**: Excluded `*.jks`, `*.keystore`, and `apps/onas_app/android/key.properties` in `.gitignore`, generated local `onas-release.jks` + `key.properties`, uploaded `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD` via `gh secret set`, updated `apps/onas_app/android/app/build.gradle.kts` (`signingConfigs.release` with `debug` fallback when unconfigured), and updated `.github/workflows/app-ci-release.yml` (`build-android`) to decode the keystore in CI.
- **Verified Checks**: `cargo test --manifest-path crates/onas-core/Cargo.toml` (`9 passed, 0 failed`), `dart analyze` (`0 errors, 0 warnings`), `flutter test` (`99 passed, 0 failed`), and `yaml.safe_load` on `app-ci-release.yml`.
- **Reference**: [[monorepo-flutter-rust]], [[cicd-native-assets]]

## 2026-12-07 — Windows `AccessibilityBridge` Crash Guard & `SynthesisScheduler` Cancel-Drain Fix
- **Root Cause (`flutter_windows.dll + 0x3c1ea`, `0xC0000005`)**: Verified via Windows Event Viewer (`APPCRASH` Event 1000/1001) and `flutter_windows.dll.pdb` (`Flutter 3.47.7`) that the crash occurred at `flutter::AccessibilityBridge::CreateRemoveReparentedNodesUpdate + 0xba` (`accessibility_bridge.cc:229`, upstream `flutter/flutter#175041` / `#195144`), triggered when background UIA/IME probes sent `WM_GETOBJECT` to `FLUTTERVIEW` and permanently activated `AccessibilityBridge`.
- **Windows `WM_GETOBJECT` Guard & Semantics Hygiene**: Subclassed `flutter_controller_->view()->GetNativeWindow()` (`SetWindowSubclass` + `comctl32.lib`) and filtered `WM_GETOBJECT` in `apps/onas_app/windows/runner/flutter_window.cpp` unless `SPI_GETSCREENREADER` is active or `ONAS_ENABLE_WINDOWS_A11Y=1` is set; isolated `_InteractiveParagraph` (`container: true, explicitChildNodes: true`) in `reader_screen.dart` and keyed busy/play-pause `Stack` children in `player_sheets.dart`.
- **Prefetch `null output` Race & WAV Error Propagation**: Serialized/awaited `_pendingCancelFuture` via `_drainPendingCancel()` before `_speech.initEngine` and `_speech.synthesizeToWav` in `SynthesisScheduler` (`apps/onas_app/lib/services/synthesis_scheduler.dart`) so unawaited async `cancelSynthesis()` cannot trip the next synthesis job's `cancel_flag`. Propagated `AtomicWavWriter::create`/`push_interleaved`/`finalize` I/O errors in `crates/onas-core/src/engine.rs` instead of swallowing via `.ok()`, and added `rename_with_retry` in `crates/onas-core/src/wav_cache.rs` for transient Windows sharing/access locks.
- **Verified Checks**: `cargo test --manifest-path crates/onas-core/Cargo.toml` (`9 passed, 0 failed`), `dart analyze` (`0 errors, 0 warnings`), `flutter test` (`95 passed, 0 failed`), `flutter build windows --debug` (`OnasAudio.exe`, `69.2s`), and `flutter build windows --release` (`OnasAudio.exe`, `42.2s`).
- **Reference**: [[monorepo-flutter-rust]], [[ui-responsive-system]]

## 2026-12-07 — Compute Backend Selection, WinHTTP Asset Downloader & `Onas Audio` Branding (`compute-backend-winhttp-and-app-branding`)
- **CPU-Default Compute Backend & Dynamic Threads**: Added `ComputeBackendPreference` (`Cpu` default, `Gpu` for `"vulkan"`/`"metal"` with `"cpu"` fallback) and `EngineStatus.backend_fallback_reason` in `crates/onas-core/src/engine.rs` & `api.rs`, preserving the `audio.cpp` C ABI (`>= 0.5.0`) unchanged. Added `DeviceComputeSpecs` (`logicalCores`, `recommendedThreads = clamp(logicalCores ~/ 2, 2, 8)`), persisted `ttsComputeBackend` and `ttsThreads` in Drift `AppSettings`, removed hard-coded `threads: 4`, added serialized `SynthesisScheduler.reinitEngine` with automatic `EngineTelemetryTracker.reset()`, and updated `VoicesEngineScreen` & `PocHomeBody` (plus `flutter_a11y_agent` fixes raising Light `success`/`destructive` contrast `>= 5.5:1`).
- **Windows Native WinHTTP Downloader (`win_http`)**: Added `win_http: ^0.2.3` so Windows downloads route through native Schannel TLS, Windows Certificate Store, and system proxy (`WinHttpClient.defaultConfiguration()`), fixing `sea_g2p.bin` SSL failures on Windows portable builds; hardened `TtsAssetManager` with `User-Agent`, bounded network retries + `Range` resume, Windows `.part` rename-lock retries, and `100ms` progress throttling.
- **Cross-Platform Branding (`Onas Audio` / `OnasAudio.exe`)**: Unified display titles to `Onas Audio` across Windows/Android/iOS/macOS/Linux/Web (preserving `com.onas.onas_app` IDs and AppData paths), updated Windows `BINARY_NAME` to `OnasAudio` (`OnasAudio.exe`), added self-healing `CMAKE_INSTALL_PREFIX` guard in `apps/onas_app/windows/CMakeLists.txt`, and updated `scripts/installer/onas_audio.iss` and `scripts/test_windows_smtc.ps1`.
- **Verified Checks**: `cargo test --manifest-path crates/onas-core/Cargo.toml` (`9 passed, 0 failed`), `dart analyze` (`0 errors, 0 warnings`), `flutter test` (`94 passed, 0 failed`), `flutter build windows --release` (`OnasAudio.exe`, `153,088 bytes`), and `python scripts/native_hash.py --json` (`6f2aa494b0a1` / `f636da9e834e`).
- **Reference**: [[monorepo-flutter-rust]], [[ui-responsive-system]], [[cicd-native-assets]]

## 2026-12-05 — Upstream `audio.cpp` Submodule & Two-Tier Prebuilt CI/CD (`submodule-two-tier-prebuilt-ci`)
- **Submodule & Deterministic Hashing**: Pinned upstream `https://github.com/0xShug0/audio.cpp.git` as `third_party/audio.cpp` (commit `6f2aa494b0a1`, non-recursive checkout since `ggml`/`sentencepiece` are vendored), added `.gitattributes` (`**/frb_generated.* linguist-generated=true`), and created `scripts/native_hash.py` (`AUDIOCPP_SHA` + `NATIVE_HASH` including `frb_generated.dart`).
- **Three-Mode Native Assets & iOS Static Linking**: Updated `apps/onas_app/hook/build.dart` (`ONAS_SKIP_NATIVE_BUILD=1` for mocked tests, `ONAS_PREBUILT_DIR` Cargo-free bundling under `src/rust/frb_generated.io.dart`, and submodule-first local lookup) and `crates/onas-core/build.rs` (cross-OS `rerun-if-changed`, iOS `static=audiocpp`, `c++`, `Metal`, `Foundation`, `Accelerate`).
- **Two-Tier Workflows**: Added `.github/workflows/native-bundle.yml` (`windows-x64` Vulkan, `android-arm64` Vulkan, `ios-arm64` Metal `libtool -static` publishing to GitHub Releases `native-cache`) and `.github/workflows/app-ci-release.yml`; promoted `knowledge/devops/cicd-native-assets.md` to `stable`.
- **Verified Checks**: `python scripts/native_hash.py --json` deterministic (`6f2aa494b0a1` / `99c83add541c`), YAML syntax validated, `ONAS_PREBUILT_DIR` smoke `flutter build windows --release` (`42.0s`), `cargo test --manifest-path crates/onas-core/Cargo.toml` (`8 passed, 0 failed`), `dart analyze` (`0 errors, 0 warnings`), and `flutter test` (`86 passed`).
- **Reference**: [[cicd-native-assets]], [[monorepo-flutter-rust]]

## 2026-12-04 — `SynthesisScheduler` Priority Queue, Cache-Through & Active-Chapter Protection (`synthesis-scheduler-and-cache-safety`)
- **Serial Priority Scheduler**: Added `SynthesisScheduler` (`apps/onas_app/lib/services/synthesis_scheduler.dart`) with `high`/`low` priority lanes, serialized `ensureEngineReady` (skipping redundant probes when engine is already warm/active), owner-scoped `cancelOwner` (removing blind global `cancelSynthesis()`), in-flight `dedupeKey` sharing with `low -> high` promotion, and `SynthesisPreemptedException` so `PreRenderQueueController` retries cleanly after live seeks/preemption.
- **Cache-Through & Fragment Safety**: Added `SynthesisScheduler.getOrSynthesizeUtterance` (pre-queue & pre-Rust cache lookup + auto `recordUtteranceCache` + telemetry), `AudioCacheManager.lookupChapterUtteranceCaches` batch lookup, `pinned: true` on in-progress background pre-render fragments against `500 MB` LRU eviction, `onUtteranceCached` live stream, and `protectChapterUtterances` / `releaseChapterUtterances` deferred cleanup during active Path B playback (plus Option 2 archive reuse for slow devices `avgRTF >= 1.30`).
- **Verified Checks**: `cargo test --manifest-path crates/onas-core/Cargo.toml` (`8 passed, 0 failed`), `dart analyze` (`0 errors, 0 warnings`), and full `flutter test` suite (`86 passed`).
- **Reference**: [[monorepo-flutter-rust]], [[vieneu-v3-turbo-capi]]

## 2026-12-04 — Adaptive RTF Playback Policy, Pre-Render Queue & Compute Backend Telemetry (`adaptive-rtf-prerender-and-telemetry`)
- **Explicit Compute Backend Probe**: Added `EngineStatus.active_backend` (`Option<String>`) in `crates/onas-core/src/engine.rs`, probing `"vulkan"` (Windows/Linux/Android) or `"metal"` (macOS/iOS) before `"cpu"` fallback and exposing it over FRB to Dart (`TtsController` -> `EngineTelemetryTracker`).
- **Telemetry & Adaptive Playback**: Added `EngineTelemetryTracker` (`avgRtf = totalSynthMs / totalAudioMs`, `lastTtfaMs`, `sampleCount`, `PlaybackSynthesisPolicy`: `auto` / `alwaysStream` / `alwaysPrerender`) persisted via `AudiobookRepository`. `ChapterPlaybackCoordinator` adapts lookahead (`N = 2` when `avgRtf < 0.85`, `N = 4` when `0.85 <= avgRtf < 1.30`) and pre-renders the full chapter archive before playback when `avgRtf >= 1.30` (or `alwaysPrerender`). Added `PreRenderQueueController` for pauseable/resumable multi-chapter offline pre-rendering into pinned `chapter.wav` archives.
- **UI & Accessibility**: Renamed `VoicesEngineScreen` to `Engine & Cài đặt` with `_EngineTelemetryCard` + `PreRenderQueueCard`, added per-sentence pre-render progress + non-blocking slow-device banner in `FullPlayerView`, and added `"Chuẩn bị nghe offline"` + `Icons.offline_pin_rounded` + `PreRenderQueueCard` in `ReaderScreen` TOC; verified with `flutter_a11y_agent` (all High/Medium findings resolved).
- **Reference**: [[ui-responsive-system]], [[monorepo-flutter-rust]]

## 2026-12-04 — Cross-Platform OS Media Controls, AudioSessionGuard & Background Audio (`os-media-controls-and-background-audio`)
- **Decision**: Added `OnasAudioHandler` (`audio_service 0.18.19`, `audio_service_mpris 0.2.1` for Linux MPRIS, plus built-in Android/iOS/macOS support) and `SmtcWindowsBridge` (`smtc_windows 1.1.0` for Windows SMTC, chosen over `audio_service_win 0.1.0` which fails MSVC 14.51 `/await` compilation) directly over `PlayerController` with audiobook-first compact controls (`-15s`, `Play/Pause`, `+15s`), chapter navigation, absolute chapter seek (`seekToChapterPositionMs` / `seekToChapterMs`), `1.5s`-drift throttled timeline updates, and cross-platform `artUri` resolution (`content://` Android `FileProvider` vs `file://`).
- **Unified Audio Focus**: Implemented centralized `AudioSessionGuard` (`interruptionEventStream` pausing on both `pause` and speech-friendly `duck`, plus `becomingNoisyEventStream` pause without auto-resume) and disabled duplicate `just_audio` interruption handling (`handleInterruptions: false`) so `just_audio` and `SoLoud` behave identically.
- **Platform Configs**: Configured Android `AudioService` (`foregroundServiceType="mediaPlayback"`), `MediaButtonReceiver`, `AudioServiceActivity`, `FileProvider` (`file_paths.xml` for `covers/`), iOS `UIBackgroundModes: [audio]`, and `WidgetsBindingObserver` detach cleanup in `main.dart`.
- **Verified Checks**: `cargo test --manifest-path crates/onas-core/Cargo.toml` (`7 passed, 0 failed`), `dart analyze` (`0 errors`), `flutter test` (`58 passed`, including `AudioSessionGuard`, `OnasAudioHandler`, `SmtcWindowsBridge`, and `seekToChapterMs` / `seekToChapterPositionMs`), and `flutter build windows --release` (`build\windows\x64\runner\Release\onas_app.exe` built cleanly).
- **Reference**: [[monorepo-flutter-rust]]

## 2026-12-03 — Pure 1x TTS `onas-core` + 100% File-Based Flutter Audio Player (`pure-tts-core-and-flutter-player`)
- **Decision**: Removed `cpal`, `ringbuf`, `audio.rs`, `wsola.rs`, and `PlaybackWorker` from `crates/onas-core`, reducing Rust strictly to a single-worker 1x TTS synthesizer (`synthesize_to_wav` with baked `trailing_pause_ms`, `cancel_synthesis`) and pure-Rust WAV utilities (`merge_chapter_wav`, `write_silence_wav`). Moved all audio output, gapless/sequential local playback, true pause/resume, pitch-preserving speed (`0.8x–2.0x`), and real-time position tracking to Flutter via `AudioPlayerBackend` wrapped by `SwitchableAudioPlayerBackend` supporting both `JustAudioPlayerBackend` (`just_audio 0.10.6` + `just_audio_media_kit 2.1.0` + `audio_session 0.2.4`, default) and `SoLoudPlayerBackend` (`flutter_soloud 5.4.3` with `signalsmith-stretch` `timeStretch` and `1.0x` passthrough), using 100% local file paths (zero `127.0.0.1` HTTP proxy). The active `AudioPlayerEngine` preference persists in `AppSettings` and is switchable in `VoicesEngineScreen` (`BACKEND PHÁT ÂM THANH`) and displayed in `PocHomeScreen`.
- **Orchestration & Cache**: `ChapterPlaybackCoordinator` plays completed `chapter.wav` archives directly, drives a single serial `_pumpPrefetchLoop` strictly bounded to `_activeUtteranceIndex + lookaheadCount` (`N = 2`, inline next-chapter warmup without self-deadlock), adds `debugPrint` diagnostics + transient retry/skip so synthesis errors cannot silently freeze the queue, unifies queue syncing & tail-stall recovery with `SoLoudPlayerBackend` / `JustAudioPlayerBackend` append-after-EOF hardening, tracks a hybrid timeline clock for `±15s` / scrubber seeking, and relies on `AudioCacheManager` to delete redundant utterance WAV fragments + DB rows after chapter archive assembly (preserving chapter `pinned` state).
- **Verified Checks**: `cargo test --manifest-path crates/onas-core/Cargo.toml` (`7 passed, 0 failed`), `dart analyze` (`0 errors`), `flutter test` (`51 passed`, including `SwitchableAudioPlayerBackend`, `JustAudioPlayerBackend` & `SoLoudPlayerBackend` append-after-EOF hardening, multi-utterance sliding `N = 2` prefetch, warmup without self-deadlock, tail-stall & error recovery, `VoicesEngineScreen` backend switching, `AppSettings` persistence, and WCAG tap-target & text-contrast guideline checks in `poc_home_screen_test.dart`).
- **Reference**: [[monorepo-flutter-rust]]

## 2026-12-03 — Responsive UI/UX System Defined for Onas (`apps/onas_app`)
- **Decision**: Adopt *Warm Paper* Light (`#FFFBEB` bg, `#0F172A` text, `#D97706` accent) + *Low-Glare Slate* Dark (`#0F1419` bg, `#F1F5F9` text, `#F59E0B` accent) tokens with `Inter` UI + tabular numerals and adaptive `LayoutBuilder` breakpoints (`< 600dp`, `600–839dp`, `>= 840dp`) plus `MediaQuery.displayFeaturesOf` foldable hinge support and short-landscape (`height < 500dp`) reflow.
- **Reference**: [[ui-responsive-system]]

## 2026-12-03 — Flutter + FRB v2 (Native Assets) + `crates/onas-core` Windows Verification
- **Setup**: Removed Tauri PoC shell (`src/`, `src-tauri/`); extracted `crates/onas-core` (`flutter_rust_bridge = 2.13.0`) and created `apps/onas_app` (Flutter `3.47.7`, Dart `3.13.5`) with `hook/build.dart` bundling `onas_core.dll` and prebuilt `audiocpp.dll` (`DynamicLoadingBundled`).
- **Observed Results (`onas_app.exe`, 4 CPU threads, warm session)**:
  - Multi-sentence VI+EN+numbers paragraph: `TTFA = 141 ms`, `186 frames` (`14.90 s` audio), `elapsed = 4.76 s`, `RTF = 0.319`, `underruns = 0`.
  - Short sentence `"Xin chào."` (PR #234): `TTFA = 145 ms`, `11 frames` (`0.88 s` audio), `elapsed = 0.40 s`, `RTF = 0.457`, `underruns = 0`.
- **Automated Checks**: `cargo test -p onas-core` (`4 passed, 1 ignored`), `dart analyze` (0 issues), `flutter test` with `mockito` + `WidgetTester` (`4 passed`).

## 2026-12-03 — Thin Rust Core Boundary (DB & EPUB Moved to Flutter)
- **Decision**: Keep local database (`drift`/SQLite/ObjectBox) and EPUB parsing (Dart `Isolate`) inside `apps/onas_app` (Flutter/Dart) rather than `crates/onas-core`.
- **Rationale**: Eliminates unnecessary FFI serialization for library queries, reading progress updates, and chapter text/cover rendering, while leveraging Flutter's reactive DB ecosystem (`drift` streams). `crates/onas-core` stays a focused, stateless speech/audio engine (`sea-g2p-rs` + `libaudiocpp` + `cpal`/WAV).

## 2026-12-03 — Architecture Selection: Flutter + FRB v2 (Native Assets) + `onas-core` Monorepo
- **Decision**: Adopt a monorepo combining Flutter (`apps/onas_app`) with `flutter_rust_bridge` v2 (`Native Assets` via `hook/build.dart`) and a shared pure-Rust crate (`crates/onas-core`).
- **Rationale**: Single UI codebase across Windows, macOS, Linux, Android, and iOS; mature mobile audiobook ecosystem (`audio_service`, `just_audio`) for lock-screen controls and background playback; seamless bundling of Rust + prebuilt C/C++ libraries via Dart Native Assets.
- **Reference**: [[monorepo-flutter-rust]]

## 2026-12-02 — Windows PoC Verification (Tauri 2 + `libaudiocpp` + `sea-g2p-rs` + `cpal`)
- **Setup**: `vieneu-v3-turbo-q8_0.gguf` (179.2 MB), `sea_g2p.bin` (59.9 MB), Ngọc Huyền PR #234 voice (`63x16` `ref_codes.txt`, `192-d` `speaker.emb.txt`), CPU backend (`4 threads`), native WASAPI output (`48000 Hz, 2 ch`).
- **Observed Results (Interactive Windows App)**:
  - Warm session across 8 consecutive utterances: `TTFA = 79–125 ms`, `RTF = 0.324–0.359`, `underruns = 0`.
  - Short phrase `"Tư duy logic"`: `TTFA = 86–97 ms`, `13–14 frames` (`1.04–1.12 s`), `RTF = 0.324–0.335`, no repetition.
  - Long utterance (`15.23 s` audio): `TTFA = 125 ms`, `191 frames`, `elapsed = 4.94 s`, `RTF = 0.325`, `underruns = 0`.
- **Observed Results (Release Rust Benchmark `e2e_streaming_ngoc_huyen_pr234_benchmark`)**:
  - `"Hành lý."` (PR #234 regression case): `TTFA = 137.2 ms`, `11 frames` (`0.88 s`), `elapsed = 0.37 s`, `RTF = 0.419`.
  - Multi-sentence paragraph: `TTFA = 166.2 ms`, `81 frames` (`6.55 s`), `elapsed = 3.13 s`, `RTF = 0.478`.
- **Git Commits**:
  - `onas-audio`: `3fc20ad` (`feat: initial Tauri 2 VieNeu-TTS v3 Turbo streaming PoC`)
  - `audio.cpp` (`feat/vieneu-v3-turbo-streaming`): `a4177fee` (`capi: add audiocpp_stream_set_event_callback for push-based streaming`)

## 2026-12-02 — Ngọc Huyền (PR #234) Voice Asset Finding
- **Finding**: HuggingFace `pnnbao-ump/VieNeu-TTS-v3-Turbo/gguf/voices/ngoc_huyen/speaker.emb.txt` still held the legacy embedding (`[-0.58458799, 1.75575495, ...]`), whereas `pnnbao97/VieNeu-TTS` PR #234 (`34b1d4495aace58fd5caed6ca36146396129ec2d`, `src/vieneu/assets/voices_v3_turbo.json`, preset `"Ngọc Huyền"`) contains the recalculated 192-d embedding (`[-1.796121, 1.700035, -0.325249, ...]`) that fixes short-sentence repetition (issue #219).
- **Mitigation**: `scripts/fetch_assets.py` extracts `speaker.emb.txt` and `ref_codes.txt` directly from PR #234 and validates 192 finite floats and 16-column integer frames.


## 2026-12-04 — Android `arm64-v8a` Cross-Compile & `TtsAssetManager`

- **Cross-Compile (`audio.cpp`)**: Built `libaudiocpp.so` for `android-arm64` (`NDK 28.2.13676358`, `-DANDROID_ABI=arm64-v8a`, `-DANDROID_PLATFORM=android-24`, `-DANDROID_STL=c++_shared`, `-DENGINE_ENABLE_NATIVE_CPU=OFF` to avoid host `-mcpu=native` failure) with `vieneu_v3_turbo` shared C API; bundled `libc++_shared.so` and `libomp.so` via `apps/onas_app/hook/build.dart`.
- **Android Build Fixes**: Added `aarch64-linux-android` to `crates/onas-core/rust-toolchain.toml`, added `INTERNET` permission + `usesCleartextTraffic="true"` in `AndroidManifest.xml`, and set `kotlin.incremental=false` in `apps/onas_app/android/gradle.properties` for cross-drive (`C:\` Pub Cache vs `D:\` repo) Windows builds.
- **Asset Downloader (`tts-asset-downloader`)**: Added pure-Dart `TtsAssetManager` (`apps/onas_app/lib/services/tts_asset_manager.dart`) resolving `ApplicationSupportDirectory/vieneu` on mobile/packaged builds (preserving dev repo `assets/vieneu` when ready), with HTTP `Range` resume, `.part` atomic writes, SHA-256 verification for all 4 VieNeu-TTS v3 Turbo files (~239.1 MB), and download UI in `VoicesEngineScreen`. Verified `cargo test` (7/7), `dart analyze` (0 errors), `flutter test` (66/66), and `app-debug.apk` install/launch on SM T505 (`R9TR70QMQTR`).


## 2026-12-04 — Native Win32 `SmtcBridge` (`GetForWindow`)

- **Windows SMTC Migration (`native-windows-smtc-bridge`)**: Removed `smtc_windows` (`1.1.0`, whose headless `MediaPlayer::new()` was ignored by Windows 11 `GlobalSystemMediaTransportControlsSessionManager` and whose `cargokit` `resolve_symlinks.ps1` broke Debug builds on hidden `AppData`). Implemented `SmtcBridge` (`apps/onas_app/windows/runner/smtc_bridge.{h,cpp}`) using pure WRL/COM (`ISystemMediaTransportControlsInterop::GetForWindow(HWND)` on `FlutterWindow`, `WM_APP` UI-thread dispatch, `IMusicDisplayProperties2::put_AlbumTitle`) over `MethodChannel('com.onas.onas_app/smtc')`. Verified `dart analyze` (0 errors), `flutter test` (67/67), and `flutter build windows --debug`.


## 2026-12-04 — Hybrid Editorial Reader & Deterministic Auto-Scroll (`editorial-reader-and-autoscroll`)

- **Editorial Reader UI**: Replaced per-sentence card list with a **Hybrid Editorial Reader** in `ReaderScreen` (`Book Page` continuous paragraph prose with `TextSpan` tap-to-seek and inline `accentSoft` highlight, plus `Focus` mode for active-sentence tracking), backed by `Paragraphs` metadata (`paragraphId`, `paragraphKind`) in `loadChapterSentences` and an `Aa` appearance sheet (`ReaderViewMode`, `ReaderFontFamily`, `15–24px` `readerFontSize`) persisted in Drift `AppSettings`.
- **Deterministic Auto-Scroll**: Implemented two-phase auto-scroll (`Scrollable.ensureVisible` -> `RenderParagraph.getBoxesForSelection` exact line positioning) with per-chapter/mode `ValueKey` reset so chapter switches and off-screen jumps reliably scroll to the active sentence without fighting manual scroll.
- **Accessibility & Contrast**: Darkened light-mode `OnasPalette.accent` to `#9A4407` (`>= 5.0:1` contrast on `#F7F2E7` and `#F2ECE1`), added `Semantics(header: true)` on reader headings and `Aa` sheet section headers, and added `semanticFormatterCallback` on the font size slider.


## 2026-12-04 — Windows SMTC Agile Delegates & WinRT E2E Verification (`fix-windows-smtc-inbound-and-e2e-test`)

- **Root Cause**: `SmtcBridge::Initialize()` (`apps/onas_app/windows/runner/smtc_bridge.cpp`) registered `ButtonPressed` and `PlaybackPositionChangeRequested` using non-agile `WRL::Callback<ITypedEventHandler<...>>` on an STA thread (`COINIT_APARTMENTTHREADED`), preventing WinRT MTA transport callbacks from marshaling back into the runner.
- **Fix & E2E Harness**: Added `Microsoft::WRL::FtmBase` (`Implements<RuntimeClassFlags<ClassicCom>, ..., FtmBase>`) to both WinRT delegates plus `OutputDebugStringA` / `debugPrint` diagnostics, and added `scripts/test_windows_smtc.ps1` (`GlobalSystemMediaTransportControlsSessionManager`) to verify `com.onas.onas_app` metadata, `TryPauseAsync()` (`Playing -> Paused`), and `TryPlayAsync()` (`Paused -> Playing`) against the live Windows binary.


## 2026-12-04 — Mobile Polish, Voice Removal, OriginOS Media Notification & Auto-Init (`mobile-polish-voice-removal-and-auto-init`)

- **Placeholder Voice Removal & `FullPlayerView` Alignment**: Removed the placeholder Voice Action Dock tile / `_showVoiceSheet` from `FullPlayerView` (`player_sheets.dart`) and `GIỌNG ĐỌC MẶC ĐỊNH` from `VoicesEngineScreen`, fixed the 5-button circular transport row alignment (`72x72` Play/Pause `Stack` + `48x48` `IconButton.outlined` in `Wrap`), centered `_SkipBadgeIcon` numerals, and applied `flutter_a11y_agent` contrast/semantics fixes (`onErrorContainer` on `"Thử lại"`, `palette.errorText` on `tonalStone`, `liveRegion: true` on asset download status, `minHeight: 48` on URL input).
- **Android 13–16 (OriginOS) Media Notification**: Added runtime `POST_NOTIFICATIONS` request (`API >= 33`) in `MainActivity.kt`, added monochrome vector `res/drawable/ic_stat_onas.xml`, and set `androidNotificationIcon: 'drawable/ic_stat_onas'` in `AudioServiceConfig`.
- **Startup TTS Auto-Init**: Added `TtsController.autoInitializeIfReady()` invoked from `OnasShellScreen.initState` to initialize the offline TTS engine in the background when all 4 VieNeu-TTS v3 Turbo assets are already ready on disk.


## 2026-12-04 — GPU (`"best"` + CPU Fallback), Multi-OS Hook & TTS Packing (`gpu-vulkan-metal-fallback-and-tts-packing`)

- **GPU Backend + Fallback (`crates/onas-core/src/engine.rs`)**: Switched `audiocpp_session_create` from `"cpu"` to `"best"` (`BackendType::BestAvailable`, selecting Vulkan on Windows/Linux/Android and Metal on macOS/iOS) with automatic fallback to `"cpu"` via `create_session_with_fallback`.
- **Multi-OS Native Assets & Android `minSdk = 29`**: Extended `apps/onas_app/hook/build.dart` to probe GPU-enabled (`vulkan`/`metal`) and CPU prebuilt `audiocpp` directories per `targetOS`, and set `minSdk = 29` in `apps/onas_app/android/app/build.gradle.kts` to match `build-vieneu-android-arm64-vulkan` (`android-29`).
- **Utterance Packing & Quote Unwrapping**: Raised `UtterancePackingConfig` defaults (`minSyllables = 10`, `minChars = 40`, signature `-v3`) and updated `SpeechTextConditioner.condition` to unwrap matching outer quotes (`"..."`, `'...'`, `“...”`, `‘...’`, `«...»`) from `speechText` while preserving `displayText`.


## 2026-12-08 — OpenAI-Compatible Remote TTS & SoLoud Live PCM Streaming (`openai-remote-tts-streaming`)

- **Remote OpenAI Provider (`OpenAiRemoteTtsClient` + `AppSettings`)**: Added `TtsProviderMode` (`local` vs `remoteOpenAi`) and persisted endpoint config (`baseUrl`, optional Bearer `apiKey`, `model`, `voice`, `sampleRate` defaulting to `24000 Hz`, cached models/voices) in Drift `AppSettings`. `OpenAiRemoteTtsClient` normalizes Base URL variants (`/v1/models`, `/v1/audio/voices` with `/v1/voices` fallback, `/v1/audio/speech` with `/v1/speech` fallback), uses `WinHttpClient` on Windows and `http.Client` elsewhere, omits `sample_rate` at `24000 Hz` for strict OpenAI compatibility, and aligns raw `s16le` PCM chunks to 2-byte sample boundaries.
- **SoLoud Live `BufferStream` & Unified Tee-Cache**: Extended `SoLoudPlayerBackend` (`flutter_soloud ^5.4.3`) to play live `s16le` mono PCM streams via `setBufferStream(BufferingType.preserved)` with `signalsmith-stretch` (`0.8x–2.0x`), pause/resume, and real-time position tracking, auto-routing `SwitchableAudioPlayerBackend` to SoLoud in remote mode without mutating the saved offline backend. `ChapterPlaybackCoordinator` tee-streams the active uncached utterance into SoLoud while recording `.wav.tmp -> .wav` via `AtomicPcmWavWriter` into `AudioCacheManager` under `remote:<endpointHash>:<model>:<voice>`, preserving `N = 2` prefetch, `±15s` seek, chapter archive merging, pinning, and `PreRenderQueueController`.
- **Weak-Device Memory Guard & Dynamic Voices**: `TtsController.autoInitializeIfReady()` skips local VieNeu GGUF initialization when `remoteOpenAi` is active; `VoicesEngineScreen`, `PocHomeScreen`, and `FullPlayerView` (`_showVoiceSheet`) support dynamic remote model/voice selection and preview. Verified `cargo test` (9/9), `dart analyze` (0 errors/warnings), and `flutter test` (118/118).


## 2026-12-10 — Windows Portable AVX2 Fix, Workflow-Aware CI Cache & PR #1616 Sync (`fix-windows-avx2-portability-and-ci-cache`, `v0.3.2`)

- **Windows `v0.3.1` Crash Root Cause (`0xc000001d`)**: Windows Event Viewer on `Intel(R) Core(TM) Ultra 5 225H` traced startup crashes in both the Inno Setup installer and portable ZIP to `audiocpp.dll` (`STATUS_ILLEGAL_INSTRUCTION`). Because `.github/workflows/native-bundle.yml` omitted `-DENGINE_ENABLE_NATIVE_CPU=OFF`, `audio.cpp/CMakeLists.txt` forced `GGML_NATIVE=ON`, probing `/arch:AVX512` on GitHub Actions' AVX-512 runner CPU before `RustLib.init()` / `flutter_window.cpp` showed the window.
- **Portable AVX2 & CI Guard + Redistributable Bundling**: Added `-DENGINE_ENABLE_NATIVE_CPU=OFF -DGGML_NATIVE=OFF -DGGML_AVX512=OFF -DGGML_AVX2=ON` plus a CI configure assertion rejecting `/arch:AVX512`, aligned `ONAS_PREBUILT_DIR` on Windows and iOS in `.github/workflows/app-ci-release.yml`, and staged `msvcp140.dll`, `vcruntime140.dll`, `vcruntime140_1.dll`, and `vcomp140.dll` into `Release/` before packaging.
- **Workflow-Aware Cache Keys & `audio.cpp` PR #1616 Sync**: Extended `scripts/native_hash.py` to hash `.github/workflows/native-bundle.yml` into both `AUDIOCPP_CACHE_KEY` (`audiocpp-<target>-<AUDIOCPP_CACHE_KEY>.tar.gz`) and `NATIVE_HASH`, bumped `third_party/audio.cpp` to `990bb95e` (past PR #1616 `8b5bfaf4`), and removed the temporary `GGML_VK_PREFER_HOST_MEMORY=1` override in `crates/onas-core/src/engine.rs` (keeping Android-only `GGML_VK_DISABLE_MMVQ=1`).
