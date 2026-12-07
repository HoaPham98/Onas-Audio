# Tasks

## 1. Progress Bar Actual Duration & Responsive Width

- [x] 1.1 Add `onDurationSecondsChanged` callback to `ChapterPlaybackCoordinator` (`apps/onas_app/lib/controllers/chapter_playback_coordinator.dart`) emitting resolved duration in seconds from archive `durationMs`, `_initHybridTimelineAndBufferedSeconds`, and utterance duration updates; wire into `PlayerController` (`apps/onas_app/lib/controllers/player_controller.dart`) to override `chapterDurationSeconds` and reset on chapter/book switch; verify with `dart analyze` (`BypassSandbox: true`).
- [x] 1.2 Replace fixed `SizedBox(width: 220)` around `fullPlayerPrerenderProgress` in `FullPlayerView` (`apps/onas_app/lib/widgets/player_sheets.dart`) with a responsive `ConstrainedBox(maxWidth: 320)` + `width: double.infinity` and add/update unit & widget tests in `apps/onas_app/test/chapter_playback_coordinator_test.dart` and `apps/onas_app/test/responsive_shell_test.dart`; verify with `flutter test` (`BypassSandbox: true`).

## 2. Android Release Keystore & CI Signing Pipeline

- [x] 2.1 Add `*.jks`, `*.keystore`, and `apps/onas_app/android/key.properties` to `.gitignore`, generate `apps/onas_app/android/onas-release.jks` via `keytool` and create `apps/onas_app/android/key.properties`, then upload `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD` to GitHub Secrets via `gh secret set` (`BypassSandbox: true`); verify `git status` shows neither secret file.
- [x] 2.2 Update `apps/onas_app/android/app/build.gradle.kts` to configure `signingConfigs.create("release")` from CI env vars or `key.properties` (with `debug` fallback) and update `.github/workflows/app-ci-release.yml` (`build-android`) to decode `ANDROID_KEYSTORE_BASE64` when present; verify YAML syntax with Python `yaml.safe_load`.

## 3. Full Verification & Release Readiness

- [x] 3.1 Run full verification (`cargo test --manifest-path crates/onas-core/Cargo.toml`, `dart analyze`, `flutter test`) and update `knowledge/log.md`.
