# android-release-signing Specification

## Purpose
TBD - created by archiving change fix-progress-bar-and-android-signing. Update Purpose after archive.

## Requirements

### Requirement: Consistent Android Release Keystore Signing
The Android build SHALL sign release APKs and AABs with a persistent release keystore configured via gitignored `android/key.properties` or CI environment variables (`ANDROID_KEYSTORE_PATH`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`), falling back to `debug` signing only when no release signing configuration is present.

#### Scenario: CI builds Android release APK with persistent GitHub Secrets
- **WHEN** the `build-android` workflow runs with `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, and `ANDROID_KEY_PASSWORD` secrets configured
- **THEN** the workflow decodes the keystore to a temporary file, signs the release APK and AAB consistently across tags, and allows in-place Android APK updates without signature mismatch errors

#### Scenario: Local developer builds release without keystore secrets
- **WHEN** a developer runs `flutter build apk --release` locally without `key.properties` or signing environment variables
- **THEN** Gradle falls back to `debug` signing so local verification builds still succeed

### Requirement: Keystore Secret Hygiene in Version Control
The repository `.gitignore` SHALL exclude keystore binaries (`*.jks`, `*.keystore`) and `apps/onas_app/android/key.properties` so signing credentials are never committed to Git.

#### Scenario: Local keystore and key.properties remain untracked
- **WHEN** a release keystore and `key.properties` exist under `apps/onas_app/android/`
- **THEN** `git status` does not show them as tracked or untracked files ready to be committed
