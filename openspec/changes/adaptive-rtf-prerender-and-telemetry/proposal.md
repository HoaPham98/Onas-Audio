# Proposal

## Why

Users currently have no visibility in the UI into whether VieNeu-TTS v3 Turbo is running on `Vulkan`, `Metal`, or `CPU` fallback, nor what the device's weighted average Real-Time Factor (`avgRTF`) is during real audiobook playback. On slower devices (`RTF >= 1.3`), live streaming stalls repeatedly between utterances; pairing `activeBackend` + `avgRTF` telemetry with an adaptive streaming/pre-render policy and a pauseable multi-chapter pre-render queue gives weak devices smooth offline playback without hard-disabling streaming.

## What Changes

- **Explicit Compute Backend Reporting (`Vulkan` / `Metal` / `CPU`)**: Update `crates/onas-core` (`engine.rs`, `api.rs`) to attempt the platform GPU backend (`"vulkan"` on Windows/Linux/Android, `"metal"` on macOS/iOS) before falling back to `"cpu"`, and expose `active_backend: Option<String>` in `EngineStatus` (regenerating FRB bindings).
- **Weighted Average RTF & Engine Telemetry**: Track cumulative `totalSynthMs` and `totalAudioMs` across both `ChapterPlaybackCoordinator` and `TtsController` (persisted/resettable), and display `Compute Backend`, `RTF trung bình`, `TTFA gần nhất`, and `Số câu đã đo` in `VoicesEngineScreen`.
- **Adaptive Streaming Policy & Multi-Chapter Pre-render Queue**:
  - Add `PlaybackSynthesisPolicy` (`auto`, `alwaysStream`, `alwaysPrerender`) persisted in `AppSettings`: in `auto` mode, `avgRTF < 0.85` streams with `N = 2` lookahead, `0.85 <= avgRTF < 1.30` uses deep buffering (`N = 4` lookahead), and `avgRTF >= 1.30` pre-renders the chapter archive before starting playback (with manual override available in Engine Settings).
  - Add a pauseable/resumable **Chapter Pre-render Queue** (`PreRenderQueueController`) allowing users to pre-render the next `N` chapters or an entire book into pinned `chapter.wav` archives with per-chapter progress and cancel/resume controls.

## Capabilities

### New Capabilities

(None)

### Modified Capabilities

- `local-tts-streaming`: Report resolved `active_backend` (`vulkan`, `metal`, `cpu`) in `EngineStatus` by trying platform GPU explicitly before `"cpu"` fallback.
- `flutter-streaming-ui`: Surface active compute backend badge, weighted average RTF (`avgRTF`), and synthesis policy controls in `VoicesEngineScreen`.
- `chapter-playback-coordinator`: Track real-time weighted `avgRTF`, adapt lookahead/pre-render behavior by `avgRTF` thresholds, and support a pauseable multi-chapter pre-render queue.

## Impact

- **Affected code**: `crates/onas-core/src/{engine.rs,api.rs,frb_generated.rs}`, `apps/onas_app/lib/services/{speech_service.dart,engine_telemetry_tracker.dart}`, `apps/onas_app/lib/controllers/{tts_controller.dart,chapter_playback_coordinator.dart,player_controller.dart,prerender_queue_controller.dart}`, `apps/onas_app/lib/data/audiobook_repository.dart`, `apps/onas_app/lib/screens/voices_engine_screen.dart`, and unit/widget tests.
- **Architecture & C ABI**: Aligns with `knowledge/architecture/monorepo-flutter-rust.md`, `knowledge/devops/cicd-native-assets.md`, and `knowledge/design/ui-responsive-system.md` (Section 5: Adaptive Telemetry & Offline Pre-Render UX). Preserves `audio.cpp` C ABI `>= 0.5.0` without modifying `audio.cpp`.
