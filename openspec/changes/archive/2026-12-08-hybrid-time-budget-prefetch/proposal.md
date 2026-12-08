# Proposal

## Why

The playback prefetch pipeline currently uses a fixed utterance-count lookahead (`N = 2` normally or `N = 4` under medium-slow local RTF). Because `UtterancePacker` merges clauses between ~40 and ~220 characters (~1.5s short dialogue lines up to ~12–14s prose clauses), fixed-count lookahead buffers only 2–4 seconds on rapid dialogue (causing audible underruns at `1.5x–2.0x` playback speed or under remote network jitter) while over-synthesizing ~45–55 seconds on long prose under `N = 4` (wasting API/CPU work on seeks or early exits).

## What Changes

- Replace fixed utterance-count lookahead with a **hybrid time-budgeted lookahead window** (`PrefetchBudget`: `targetRealSeconds`, `minUtterances`, `maxUtterances`) evaluated in real playback time (`cachedAudioMs / speed`).
- Configure mode- and RTF-aware default budgets:
  - **Remote OpenAI mode**: `targetRealSeconds = 18`, `minUtterances = 2`, `maxUtterances = 6`.
  - **Local Offline mode (normal / `alwaysStream`)**: `targetRealSeconds = 20`, `minUtterances = 2`, `maxUtterances = 6`.
  - **Local Offline mode (deep-buffer `0.85 <= avgRTF < 1.30` under `Auto`)**: `targetRealSeconds = 40`, `minUtterances = 4`, `maxUtterances = 8`.
- Wake the prefetch loop from `setSpeed()` whenever playback speed increases so headroom stays above `targetRealSeconds` in wall-clock playback time.
- Keep next-chapter utterance-0 warmup active when nearing the end of the active chapter (`remainingAhead < budget.minUtterances`) while preserving `"Hết chương hiện tại"` sleep-timer suppression.

## Capabilities

### New Capabilities
- None.

### Modified Capabilities
- `prefetch-tts-pipeline`: Update bounded lookahead window requirements from fixed `N = 2` utterances to a speed-aware hybrid time budget (`targetRealSeconds` bounded by `[minUtterances, maxUtterances]`).
- `chapter-playback-coordinator`: Update adaptive streaming lookahead thresholds in `EngineTelemetryTracker` and `ChapterPlaybackCoordinator` to emit `PrefetchBudget` tiers (`20s / [2, 6]` normal, `40s / [4, 8]` deep-buffer, `avgRTF >= 1.30` pre-render) and trigger prefetch re-evaluation on speed increases.

## Impact

- **Affected Flutter/Dart code (`apps/onas_app`)**:
  - `lib/services/engine_telemetry_tracker.dart`: Add `PrefetchBudget` value type and `effectivePrefetchBudget` getter while retaining `effectiveLookaheadCount` for compatibility.
  - `lib/controllers/chapter_playback_coordinator.dart`: Update `_findNextUncachedLookaheadTarget`, `_warmupNextChapterFirstUtterance` trigger condition, and `setSpeed` prefetch wake-up.
  - Unit tests in `test/chapter_playback_coordinator_test.dart`, `test/remote_playback_coordinator_test.dart`, and `test/engine_telemetry_tracker_test.dart` (or existing telemetry tests).
- **Architecture & C ABI contracts**: Per `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/engine/vieneu-v3-turbo-capi.md`, orchestration and prefetch scheduling belong purely to the Flutter/Dart application layer. Neither the monorepo boundary, Rust `crates/onas-core`, `audio.cpp` C ABI (`>= 0.5.0`), `hook/build.dart`, nor the Drift SQLite schema is modified.
