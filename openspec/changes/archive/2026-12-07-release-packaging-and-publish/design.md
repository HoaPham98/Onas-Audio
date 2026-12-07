# Design

## Context

See `proposal.md` for motivation. This design builds on the existing two-tier prebuilt CI (`knowledge/devops/cicd-native-assets.md` and `knowledge/architecture/monorepo-flutter-rust.md`) without altering `hook/build.dart`, Rust FFI, or `audio.cpp` C ABI.

## Goals / Non-Goals

**Goals:**
- Produce ready-to-distribute release files for Windows (Inno Setup `.exe` + portable `.zip`), Android (`.apk`), and iOS (unsigned `.ipa`).
- Sync app `--build-name` with `v*` Git tags automatically during tag builds.
- Publish a GitHub Release with `SHA256SUMS.txt` and generated release notes on `refs/tags/v*`.

**Non-Goals:**
- Apple Developer code signing / notarization / TestFlight upload (deferred until signing certificates are provisioned in GitHub Secrets).
- Google Play Store release keystore signing (current debug-signed APK is installable for GitHub Releases; Play Store keystore can be added separately).
- WiX `.msi` packaging (Inno Setup `.exe` is chosen for simpler Flutter desktop bundling).

## Decisions

1. **Inno Setup (`scripts/installer/onas_audio.iss`) over WiX `.msi`**
   - *Rationale*: `windows-latest` runners preinstall Inno Setup 6 (`ISCC.exe`), and Inno Setup handles recursive `Release/` directory trees (`onas_app.exe`, DLLs, `data/`), Start Menu/Desktop shortcuts, and uninstallers in a single ~40-line `.iss` file without XML component GUID maintenance.
   - *Portable fallback*: Also zip `Release/` into `Onas-Audio-<version>-windows-x64-portable.zip` for users who prefer no installer.

2. **Unsigned `.ipa` via `Payload/Runner.app`**
   - *Rationale*: `flutter build ios --release --no-codesign` already succeeds on `macos-latest`. Wrapping `Runner.app` in `Payload/Runner.app` with `zip -qry` produces a valid `.ipa` for AltStore, SideStore, Sideloadly, and TrollStore. Release notes will explicitly state that the `.ipa` is unsigned and requires sideloading.

3. **Tag-driven `--build-name` without mutating `pubspec.yaml`**
   - *Rationale*: On `refs/tags/vX.Y.Z`, passing `--build-name=X.Y.Z` to `flutter build` ensures Windows, Android, and iOS binaries report the exact release version without requiring a version-bump commit. On `main` pushes, `flutter build` uses `pubspec.yaml` (`1.0.0+1`).

4. **Dedicated `publish-release` job gated on `startsWith(github.ref, 'refs/tags/v')`**
   - *Rationale*: Keeps `main` branch CI fast (uploads workflow artifacts only) and guarantees `native-cache` release is never touched by app release publishing.

## Risks / Trade-offs

- **Windows SmartScreen warning on unsigned `.exe`** → Expected for open-source releases without an EV code-signing certificate; mitigated by providing `SHA256SUMS.txt` and a portable `.zip`.
- **iOS unsigned `.ipa` cannot install directly via Safari/Xcode without re-signing** → Mitigated by naming the file `*-unsigned.ipa` and documenting sideloading tools in the release body.
- **`ISCC.exe` path variation on GitHub Windows runners** → Mitigated by checking `Program Files (x86)\Inno Setup 6\ISCC.exe` and falling back to `choco install innosetup -y`.
