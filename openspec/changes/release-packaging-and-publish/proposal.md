# Proposal

## Why

Tier 2 CI (`.github/workflows/app-ci-release.yml`) currently builds release artifacts for Windows, Android, and iOS, but only uploads temporary workflow artifacts and does not package distributable Windows installers (`.exe`), iOS `.ipa` archives, or publish a GitHub Release when a `v*` tag is pushed. Now that branding assets (logo, app icons, README) and two-tier prebuilt CI are verified on `main`, users need automated, versioned release downloads for Windows, Android, and iOS.

## What Changes

- Add an Inno Setup installer script (`scripts/installer/onas_audio.iss`) that packages the Windows Flutter Release bundle (`onas_app.exe`, `flutter_windows.dll`, `onas_core.dll`, `audiocpp.dll`, `data/`) using `apps/onas_app/windows/runner/resources/app_icon.ico`.
- Update `.github/workflows/app-ci-release.yml` so `build-windows` produces both an Inno Setup installer (`Onas-Audio-<version>-windows-x64-setup.exe`) and a portable archive (`Onas-Audio-<version>-windows-x64-portable.zip`).
- Update `build-ios` in `.github/workflows/app-ci-release.yml` to wrap `Runner.app` into an unsigned `.ipa` (`Onas-Audio-<version>-ios-arm64-unsigned.ipa`) for sideloading (AltStore / SideStore / Sideloadly / TrollStore).
- Update `build-android` in `.github/workflows/app-ci-release.yml` to produce versioned `Onas-Audio-<version>-android-arm64.apk` (alongside `app-release.aab` CI artifact).
- Pass `--build-name` derived from the `v*` Git tag (falling back to `pubspec.yaml` on branch pushes) to `flutter build` across all three platforms so app binaries match the release tag.
- Add a `publish-release` job in `.github/workflows/app-ci-release.yml` (triggered only on `refs/tags/v*`) that collects all platform release files, generates `SHA256SUMS.txt`, and publishes a GitHub Release without touching the rolling `native-cache` release.

## Capabilities

### New Capabilities
- `release-packaging-and-publish`: Automated multi-platform release packaging (Windows Inno Setup `.exe` + portable `.zip`, Android `.apk`, iOS unsigned `.ipa`, `SHA256SUMS.txt`) and tag-triggered GitHub Release publishing.

### Modified Capabilities
- None.

## Impact

- **OKF References**: Aligns with `knowledge/architecture/monorepo-flutter-rust.md` and `knowledge/devops/cicd-native-assets.md`.
- **Architecture & C ABI**: Unchanged. `crates/onas-core` FFI, `third_party/audio.cpp` C ABI (`>= 0.5.0`), `hook/build.dart`, and Tier 1 `native-bundle.yml` are not modified.
- **Files**:
  - New: `scripts/installer/onas_audio.iss`
  - Modified: `.github/workflows/app-ci-release.yml`
