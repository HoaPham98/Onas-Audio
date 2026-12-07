# Tasks

## 1. Windows Inno Setup Installer & Portable Packaging

- [x] 1.1 Create `scripts/installer/onas_audio.iss` targeting `apps/onas_app/build/windows/x64/runner/Release/` with `apps/onas_app/windows/runner/resources/app_icon.ico`, Start Menu/Desktop shortcuts, and version defines (`AppVersion`, `OutputDir`, `OutputBaseFilename`); verify locally or via syntax check that all referenced paths exist (`Test-Path apps/onas_app/windows/runner/resources/app_icon.ico`).
- [x] 1.2 Update `build-windows` in `.github/workflows/app-ci-release.yml` to compile `scripts/installer/onas_audio.iss` via `ISCC.exe` (with `choco install innosetup` fallback) into `Onas-Audio-<version>-windows-x64-setup.exe`, compress `Release/` into `Onas-Audio-<version>-windows-x64-portable.zip`, and upload both in artifact `onas-windows-x64`; verify YAML validity and `dart analyze` / `flutter test` remain green.

## 2. iOS Unsigned IPA & Android Versioned APK Packaging

- [x] 2.1 Update `build-ios` in `.github/workflows/app-ci-release.yml` to wrap `apps/onas_app/build/ios/iphoneos/Runner.app` into `Payload/Runner.app` and zip into `Onas-Audio-<version>-ios-arm64-unsigned.ipa`, uploading it in artifact `onas-ios-arm64-unsigned`; verify workflow YAML syntax.
- [x] 2.2 Update `build-android` in `.github/workflows/app-ci-release.yml` to copy `app-release.apk` to `Onas-Audio-<version>-android-arm64.apk` and upload both `.apk` and `.aab` in artifact `onas-android-arm64`; verify `dart analyze` and `flutter test` pass.

## 3. Tag Version Sync & GitHub Release Publishing

- [x] 3.1 Add tag-version resolution (`--build-name=${GITHUB_REF_NAME#v}` when `refs/tags/v*`, otherwise `pubspec.yaml` default) to `build-windows`, `build-android`, and `build-ios` in `.github/workflows/app-ci-release.yml`; verify YAML syntax with Python `yaml.safe_load`.
- [x] 3.2 Add `publish-release` job in `.github/workflows/app-ci-release.yml` gated on `startsWith(github.ref, 'refs/tags/v')` (`needs: [build-windows, build-android, build-ios]`) to download artifacts, generate `SHA256SUMS.txt`, and create the GitHub Release via `gh release create` / `softprops/action-gh-release@v2` with sideloading note for unsigned iOS `.ipa`; verify `cargo test --manifest-path crates/onas-core/Cargo.toml`, `dart analyze`, `flutter test`, and GitHub Actions run on `main` + `v*` tag.
