# release-packaging-and-publish Specification

## Purpose
Defines automated multi-platform release packaging and GitHub Release publishing for Onas Audio across Windows (`.exe` installer and portable `.zip`), Android (`.apk`), and iOS (unsigned `.ipa`).

## Requirements

### Requirement: Windows Release Packaging
The CI release workflow SHALL package the Windows release bundle into both an Inno Setup installer (`Onas-Audio-<version>-windows-x64-setup.exe`) and a portable archive (`Onas-Audio-<version>-windows-x64-portable.zip`) containing `onas_app.exe`, runtime DLLs (`flutter_windows.dll`, `onas_core.dll`, `audiocpp.dll`), and `data/`.

#### Scenario: Windows installer and portable zip produced
- **WHEN** `build-windows` completes in `.github/workflows/app-ci-release.yml`
- **THEN** Inno Setup compiles `scripts/installer/onas_audio.iss` into `Onas-Audio-<version>-windows-x64-setup.exe` and compresses the `Release/` directory into `Onas-Audio-<version>-windows-x64-portable.zip`

### Requirement: iOS Unsigned IPA Packaging
The CI release workflow SHALL wrap the unsigned iOS `Runner.app` bundle inside `Payload/Runner.app` and archive it as `Onas-Audio-<version>-ios-arm64-unsigned.ipa` for sideloading.

#### Scenario: Unsigned IPA generated from Runner.app
- **WHEN** `build-ios` finishes `flutter build ios --release --no-codesign`
- **THEN** the job creates `Onas-Audio-<version>-ios-arm64-unsigned.ipa` containing `Payload/Runner.app` and uploads it as a release artifact

### Requirement: Android Release APK Packaging
The CI release workflow SHALL produce a versioned Android arm64 APK (`Onas-Audio-<version>-android-arm64.apk`) alongside the release AAB.

#### Scenario: Versioned APK produced
- **WHEN** `build-android` finishes building the release APK and AAB
- **THEN** the job outputs `Onas-Audio-<version>-android-arm64.apk` for GitHub Release attachment

### Requirement: Tag-Driven Version Synchronization and GitHub Release Publishing
When triggered by a `v*` Git tag, the workflow SHALL pass the tag version (`--build-name`) to `flutter build` on all platforms, generate `SHA256SUMS.txt`, and publish a GitHub Release without modifying the rolling `native-cache` release.

#### Scenario: Push of v* tag publishes GitHub Release
- **WHEN** a tag matching `v*` (e.g., `v1.0.0`) is pushed to GitHub
- **THEN** `publish-release` downloads all platform artifacts, computes `SHA256SUMS.txt`, and creates/updates the GitHub Release for that tag with the Windows `.exe`, Windows `.zip`, Android `.apk`, iOS unsigned `.ipa`, and `SHA256SUMS.txt`

#### Scenario: Push to main skips GitHub Release publishing
- **WHEN** a commit is pushed to `main` without a `v*` tag
- **THEN** `build-windows`, `build-android`, and `build-ios` run and upload workflow artifacts, while `publish-release` is skipped
