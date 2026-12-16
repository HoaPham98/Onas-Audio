# Spec Delta: release-packaging-and-publish

## MODIFIED Requirements

### Requirement: Windows Release Packaging
The CI release workflow SHALL package the Windows release bundle into both an Inno Setup installer (`Onas-Audio-<version>-windows-x64-setup.exe`) and a portable archive (`Onas-Audio-<version>-windows-x64-portable.zip`) containing `onas_app.exe`, runtime DLLs (`flutter_windows.dll`, `onas_core.dll`, `audiocpp.dll`, `onnxruntime.dll`), MSVC redistributables, and `data/`.

#### Scenario: Windows installer and portable zip produced
- **WHEN** `build-windows` completes in `.github/workflows/app-ci-release.yml`
- **THEN** Inno Setup compiles `scripts/installer/onas_audio.iss` into `Onas-Audio-<version>-windows-x64-setup.exe` and compresses the `Release/` directory (including `onnxruntime.dll`) into `Onas-Audio-<version>-windows-x64-portable.zip`

### Requirement: Android Release APK Packaging
The CI release workflow SHALL point `ONAS_PREBUILT_DIR` to the extracted `apps/onas_app/.dart_tool/onas_prebuilt` directory (containing `libonas_core.so` without `libaudiocpp.so`) and produce a versioned Android arm64 APK (`Onas-Audio-<version>-android-arm64.apk`) alongside the release AAB.

#### Scenario: Versioned APK produced
- **WHEN** `build-android` downloads `onas-native-android-arm64-<NATIVE_HASH>.tar.gz` into `apps/onas_app/.dart_tool/onas_prebuilt` and builds the release APK and AAB
- **THEN** Flutter bundles `libonas_core.so` and Gradle `onnxruntime-android:1.22.0` cleanly without `libaudiocpp.so` and outputs `Onas-Audio-<version>-android-arm64.apk`

### Requirement: Tag-Driven Version Synchronization and GitHub Release Publishing
When triggered by a `v*` Git tag, the workflow SHALL pass the tag version (`--build-name`) to `flutter build` across all 5 platforms (`windows-x64`, `linux-x64`, `macos-arm64`, `android-arm64`, `ios-arm64`), generate `SHA256SUMS.txt`, and publish a GitHub Release without modifying the rolling `native-cache` release.

#### Scenario: Push of v* tag publishes GitHub Release
- **WHEN** a tag matching `v*` (e.g., `v1.0.0`) is pushed to GitHub
- **THEN** `publish-release` downloads all 5 platform artifacts, computes `SHA256SUMS.txt`, and creates/updates the GitHub Release for that tag with Windows (`.exe`, `.zip`), Linux (`.tar.gz`), macOS (`.zip`), Android (`.apk`), iOS unsigned (`.ipa`), and `SHA256SUMS.txt`

#### Scenario: Push to main skips GitHub Release publishing
- **WHEN** a commit is pushed to `main` without a `v*` tag
- **THEN** all 5 platform build jobs run and upload workflow artifacts, while `publish-release` is skipped

## ADDED Requirements

### Requirement: Linux Release Packaging
The CI release workflow SHALL build the Linux `x64` release bundle using prebuilt `onas_core`, `libaudiocpp.so`, and `libonnxruntime.so` and package it as `Onas-Audio-<version>-linux-x64.tar.gz`.

#### Scenario: Linux release tarball produced
- **WHEN** `build-linux` completes `flutter build linux --release` in `.github/workflows/app-ci-release.yml`
- **THEN** the job packages the bundle directory containing `onas_app`, `lib/libonas_core.so`, `lib/libaudiocpp.so`, `lib/libonnxruntime.so`, and `data/` into `Onas-Audio-<version>-linux-x64.tar.gz`

### Requirement: macOS Release Packaging
The CI release workflow SHALL build the macOS `arm64` release app bundle using prebuilt `onas_core`, `libaudiocpp.dylib`, and `libonnxruntime.dylib` and package it as `Onas-Audio-<version>-macos-arm64.zip`.

#### Scenario: macOS release zip produced
- **WHEN** `build-macos` completes `flutter build macos --release` in `.github/workflows/app-ci-release.yml`
- **THEN** the job packages `onas_app.app` into `Onas-Audio-<version>-macos-arm64.zip` and uploads it as a release artifact
