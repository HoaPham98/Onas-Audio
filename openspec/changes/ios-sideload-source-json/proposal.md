# Proposal

## Why

iOS releases are published only as an unsigned `.ipa` asset, so users must download and sideload every update manually. AltStore and SideStore can detect and install updates automatically when the repository provides an AltSource JSON, but the release pipeline does not generate one. Additionally, `CFBundleVersion` currently depends on the manually maintained `+N` build number in `pubspec.yaml`, which can repeat across releases and prevent update detection.

## What Changes

- Generate an AltSource-compatible `apps.json` in the release pipeline and attach it to the GitHub Release so it is reachable at a stable URL (`https://github.com/HoaPham98/Onas-Audio/releases/latest/download/apps.json`).
- Derive the iOS build number (`CFBundleVersion` / `buildVersion`) from the first 7 hex characters of the release commit SHA converted to decimal, passed via `--build-number` only to `flutter build ios`. Android and desktop keep the `+N` build number from `pubspec.yaml`.
- Verify the generated source JSON matches the packaged IPA's `CFBundleShortVersionString` and `CFBundleVersion` before publishing.
- Update the GitHub Release body to reference the SideStore/AltStore source URL.
- Update `README.md` with Vietnamese instructions for installing and updating on iOS via SideStore/AltStore (source JSON) and LiveContainer (manual IPA re-import), plus direct GitHub Releases downloads.

## Capabilities

### New Capabilities

None.

### Modified Capabilities

- `release-packaging-and-publish`: extend iOS release behavior with commit-hash-derived build version, AltSource `apps.json` generation/publishing, and release documentation references.

## Impact

- Affected code/configuration: `.github/workflows/app-ci-release.yml`, new `scripts/generate_altstore_source.py` (with a small unittest fixture), `README.md`.
- Affected specs: `openspec/specs/release-packaging-and-publish/spec.md`.
- References `knowledge/devops/cicd-native-assets.md` (Tier 2 release workflow); no architecture or C ABI contracts are affected.
- No changes to app runtime code, Rust crates, native bundles, or Android/desktop versioning.
