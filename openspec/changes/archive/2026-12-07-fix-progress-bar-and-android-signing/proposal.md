# Proposal

## Why

1. **Player progress bar does not fill to 100%**: `PlayerController.chapterDurationSeconds` only reads the EPUB import's static word-count estimate (`activeChapter.totalDurationSeconds`) instead of the actual synthesized/archived audio duration computed by `ChapterPlaybackCoordinator` (`_totalTimelineMs()` and `archive.row.durationMs`). When TTS speech is shorter than the static estimate, the chapter finishes before the Mini-Player and Full Player progress bars reach the end; additionally, `FullPlayerView`'s pre-render progress bar uses a fixed `220px` width.
2. **Android APK updates fail signature verification**: `apps/onas_app/android/app/build.gradle.kts` signs `release` builds with `signingConfigs.getByName("debug")`, which generates a fresh random keystore on every ephemeral GitHub Actions runner (`ubuntu-latest`), preventing in-place APK upgrades across releases (`v0.2.0` → `v0.2.1`).

## What Changes

- **Actual Chapter Duration Sync**: Emit `onDurationSecondsChanged` from `ChapterPlaybackCoordinator` whenever the hybrid timeline or merged `chapter.wav` archive resolves actual duration, and update `PlayerController.chapterDurationSeconds` so Mini-Player, Full Player `Slider`, and OS media timelines reach `100%` accurately.
- **Responsive Pre-render Progress Bar**: Replace the fixed `SizedBox(width: 220)` around `fullPlayerPrerenderProgress` in `FullPlayerView` with a responsive full-width constrained bar (`ConstrainedBox(maxWidth: 320)` + `double.infinity`).
- **Android Release Keystore & CI Signing**:
  - Generate a local release keystore (`apps/onas_app/android/onas-release.jks`) and `apps/onas_app/android/key.properties`, both excluded via `.gitignore` (`*.jks`, `*.keystore`, `apps/onas_app/android/key.properties`).
  - Upload `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD` to GitHub Actions Secrets via `gh secret set`.
  - Update `apps/onas_app/android/app/build.gradle.kts` to sign `release` builds using `key.properties` or CI environment variables (falling back to `debug` only when neither is configured for local dev).
  - Update `.github/workflows/app-ci-release.yml` (`build-android`) to decode `ANDROID_KEYSTORE_BASE64` and export signing env vars when present.

## Capabilities

### New Capabilities
- `android-release-signing`: Consistent release signing for Android APK/AAB builds via gitignored local keystore configuration and GitHub Actions Secrets.

### Modified Capabilities
- `audio-player-controls-ux`: Require player progress bars (`MiniPlayerBar`, `FullPlayerView` scrubber, and pre-render progress indicator) to reflect actual synthesized/archived chapter duration and adapt cleanly to available width.

## Impact

- **Affected code**: `apps/onas_app/lib/controllers/chapter_playback_coordinator.dart`, `apps/onas_app/lib/controllers/player_controller.dart`, `apps/onas_app/lib/widgets/player_sheets.dart`, `apps/onas_app/android/app/build.gradle.kts`, `.gitignore`, `.github/workflows/app-ci-release.yml`, and `apps/onas_app/test/`.
- **Architecture & C ABI**: Pure Flutter controller/UI + Android Gradle/CI signing change aligned with `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/devops/cicd-native-assets.md`. Rust `crates/onas-core` and `audio.cpp` C ABI (`>= 0.5.0`) are unaffected.
