# Design

## Context

See `proposal.md` (`Why`) and `knowledge/design/ui-responsive-system.md` (Section 5: Adaptive Telemetry & Offline Pre-Render UX). `audio.cpp` C ABI `0.5.0` does not expose a session backend getter (`audiocpp_session_get_backend`). By attempting the explicit platform GPU backend (`"vulkan"` on Windows/Linux/Android, `"metal"` on macOS/iOS) before `"cpu"` in `crates/onas-core/src/engine.rs`, `onas-core` knows the exact resolved backend (`active_backend`) without modifying `audio.cpp`. Meanwhile, `ChapterPlaybackCoordinator` already assembles pinned `chapter.wav` archives via `AudioCacheManager` and `merge_chapter_wav`.

## Goals / Non-Goals

**Goals:**
- Expose `active_backend: Option<String>` in `EngineStatus` across Rust -> FRB -> Dart.
- Track cumulative weighted `avgRTF` (`totalSynthMs / totalAudioMs`), `lastTtfaMs`, and `sampleCount` across both `TtsController` and `ChapterPlaybackCoordinator`, persisted in `AppSettings`.
- Implement `PlaybackSynthesisPolicy` (`auto`, `alwaysStream`, `alwaysPrerender`) with `0.85` / `1.30` `avgRTF` thresholds.
- Add `PreRenderQueueController` to render multiple chapters sequentially into pinned `chapter.wav` archives with pause/resume/cancel and progress state.

**Non-Goals:**
- `.m4b` / AAC / Opus transcoding or desktop-to-mobile album export (deferred to a separate follow-up change).
- Modifying `audio.cpp` C ABI (`>= 0.5.0`).

## Decisions

1. **Explicit `"vulkan"`/`"metal"` -> `"cpu"` probe in `crates/onas-core/src/engine.rs`**
   - *Rationale*: Trying `"vulkan"` (Windows/Linux/Android) or `"metal"` (macOS/iOS) directly before `"cpu"` gives deterministic `active_backend` reporting without patching `audio.cpp` or parsing stderr logs.
   - *Alternative considered*: Passing `"best"` and parsing `audiocpp_log_set` — fragile across GGML log format changes.

2. **Shared `EngineTelemetryTracker` (`ChangeNotifier`)**
   - *Rationale*: Both `TtsController` (live test synthesis) and `ChapterPlaybackCoordinator` (audiobook synthesis) record `(synthMs, audioMs, ttfaMs)` into one shared `EngineTelemetryTracker`, persisted in Drift `AppSettings` so `avgRTF` survives restarts and can be reset when switching hardware/settings.

3. **Adaptive `PlaybackSynthesisPolicy` + Serial `PreRenderQueueController`**
   - *Rationale*: Because `onas-core` `audiocpp_session` is single-worker serialized, `PreRenderQueueController` runs chapters serially (skipping chapters that already have a `chapter.wav` archive) and yields cleanly if active playback requests synthesis or the user pauses/cancels.

## Risks / Trade-offs

- **[Risk] Pre-rendering an entire book to raw WAV consumes ~173–346 MB/hour** → Surface estimated size / chapter count and pin completed chapters; pair with existing `AudioCacheManager` fragment cleanup (utterance `.wav` fragments are deleted immediately after `merge_chapter_wav`).
- **[Risk] Changing `EngineStatus` struct requires updating FRB generated bindings** → Run `flutter_rust_bridge_codegen generate` (or update `frb_generated.*` cleanly) and verify `cargo test` + `flutter test`.
