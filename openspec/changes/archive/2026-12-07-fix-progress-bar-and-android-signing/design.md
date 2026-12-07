# Design

## Context

See `proposal.md` — Why.
1. `ChapterPlaybackCoordinator` computes accurate utterance durations in `_utteranceDurationsMs` (from cached WAV durations + `_estimateUtteranceDurationMs` for uncached utterances) and exact `archive.row.durationMs` in Archive mode, but `PlayerController.chapterDurationSeconds` only reads `activeChapter.totalDurationSeconds` (the static EPUB word-count estimate).
2. `apps/onas_app/android/app/build.gradle.kts` hardcodes `signingConfig = signingConfigs.getByName("debug")` for `release`, causing every GitHub Actions build to use a different ephemeral debug key.

## Goals / Non-Goals

**Goals:**
- Synchronize `PlayerController.chapterDurationSeconds` with actual synthesized/archived chapter duration from `ChapterPlaybackCoordinator`.
- Make `fullPlayerPrerenderProgress` fill its available bounded container width cleanly.
- Configure persistent Android release signing across local (`key.properties`) and GitHub Actions (`ANDROID_KEYSTORE_*` secrets) without exposing credentials in Git.

**Non-Goals:**
- Changing Rust `crates/onas-core` or `audio.cpp` C ABI.
- Rewriting EPUB duration estimates in SQLite on every utterance (in-memory coordinator sync is sufficient and immediate, and `ChapterArchive` already persists `durationMs`).

## Decisions

1. **Callback `onDurationSecondsChanged` from `ChapterPlaybackCoordinator` → `PlayerController`**:
   - *Rationale*: `ChapterPlaybackCoordinator` already owns `_utteranceDurationsMs`, `_totalTimelineMs()`, and `_activeArchive.row.durationMs`, and updates them whenever an archive is loaded, pre-rendered, or an utterance is synthesized (`_prepareQueueItemForUtterance`, `_synthesizePrefetchUtterance`, `_initHybridTimelineAndBufferedSeconds`). Emitting `(totalMs / 1000).round()` via `onDurationSecondsChanged` keeps `PlayerController.chapterDurationSeconds` exact in real time, and resets `_chapterDurationSecondsOverride = null` on chapter switch / book load.
2. **Dual-source Android Release Signing (`key.properties` + Env Vars + `debug` fallback)**:
   - *Rationale*: Checking `ANDROID_KEYSTORE_PATH` + `ANDROID_KEYSTORE_*` env vars first (for CI) and `android/key.properties` second (for local release builds) keeps CI clean without writing `key.properties` into the workspace, while still allowing local signed builds and safe `debug` fallback for unconfigured contributors.
   - Generate `apps/onas_app/android/onas-release.jks` (`RSA 2048`, `10000` days validity) and `apps/onas_app/android/key.properties`, add `*.jks`, `*.keystore`, `apps/onas_app/android/key.properties` to `.gitignore`, and upload secrets via `gh secret set`.

## Risks / Trade-offs

- **[Risk]** Users who installed `v0.2.0` (signed with an ephemeral CI debug key) cannot install `v0.2.1` (signed with the new release keystore) in-place once → **Mitigation**: Document in the release notes that switching from `v0.2.0` to `v0.2.1` requires a one-time uninstall; all subsequent `v0.2.x+` updates install cleanly in-place.
- **[Risk]** `gh secret set` / `keytool` credentials accidentally committed → **Mitigation**: Update `.gitignore` *before* generating `onas-release.jks` and `key.properties`, and verify `git status` shows neither file.
