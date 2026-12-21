# Design

## Context

See `proposal.md` for motivation. Current relevant state:

- Tier 2 workflow `.github/workflows/app-ci-release.yml` computes `app_version`, `tag_label`, and `build_name_arg` (`--build-name=<tag>`) in `check-native-cache`. `build-ios` runs `flutter build ios --release --no-codesign` with only `--build-name`, so `CFBundleVersion` falls back to the `+N` suffix in `apps/onas_app/pubspec.yaml` (currently `0.5.4+12`, bumped manually).
- `publish-release` downloads platform artifacts into `release-assets/`, writes `SHA256SUMS.txt`, and creates the GitHub Release with `softprops/action-gh-release@v2`.
- iOS metadata: bundle identifier `com.onas.onasApp`, deployment target `15.0`, icon at `assets/brand/logo-icon-512.png`, release asset name `Onas-Audio-v<version>-ios-arm64-unsigned.ipa`.
- AltStore/SideStore consume AltSource JSON and compare the first compatible entry of `versions[]` with the installed app; neither uses `date` to decide updates. LiveContainer does not read AltSource for guest apps.
- Reference: `knowledge/devops/cicd-native-assets.md` (Tier 2 release workflow). No app runtime or C ABI changes.

## Goals / Non-Goals

**Goals:**
- Publish one generated AltSource JSON with every tagged release at a stable HTTPS URL.
- Make iOS `CFBundleVersion`/`buildVersion` unique per commit without changing Android/desktop versioning.
- Fail the release if the published JSON and IPA metadata disagree.
- Document sideloading/updating for SideStore, AltStore, and LiveContainer in `README.md`.

**Non-Goals:**
- In-app update checking for LiveContainer or any self-update UI.
- Publishing to the App Store, AltStore PAL notarization, or a hosted web storefront.
- Changing Android/desktop build numbering or app runtime code.
- Hosting a source that lists historical iOS versions (only the latest release is needed).

## Decisions

### 1. Publish `apps.json` as a GitHub Release asset

Generate `apps.json` inside `publish-release` and include it in `release-assets/` so `softprops/action-gh-release` uploads it with the other assets. The stable source URL is:

```text
https://github.com/<owner>/<repo>/releases/latest/download/apps.json
```

- **Why:** Atomic with the release; `size`, `downloadURL`, and notes always match the attached IPA; no commit-back to `main` or extra `gh-pages` branch.
- **Alternatives:** committing `apps.json` to `main` (needs bot commit/token write-back and ordering headaches), GitHub Pages (new branch and configuration), or a static source requiring manual updates (defeats automation).

### 2. iOS-only build number derived from commit hash

Compute `int(GITHUB_SHA[0:7], 16)` in `check-native-cache` and expose it as `ios_build_number` plus `ios_build_number_arg="--build-number=<decimal>"`. Pass the argument only in `build-ios`.

- **Why:** `CFBundleVersion` and Android `versionCode` must be numeric, so the raw hex hash cannot be used. A 7-hex-digit value (max `268435455`) is always unique per commit with negligible collision risk and fits 32-bit signed integers and iOS's 18-character limit. Scoping it to iOS avoids making Android `versionCode` decrease on some commits, which blocks APK updates over an installed copy.
- **Alternatives:** commit count (`git rev-list --count HEAD`, monotonic but requires `fetch-depth: 0`; user chose the hash), raw hex (invalid numeric format), hash-derived for all platforms (Android downgrade risk).

`publish-release` consumes the same `ios_build_number` output from `check-native-cache` rather than recomputing it, keeping the build and source JSON in sync.

### 3. `scripts/generate_altstore_source.py` (Python 3 stdlib only)

New script invoked by `publish-release` before `SHA256SUMS.txt` is computed:

```text
python3 scripts/generate_altstore_source.py \
  --ipa release-assets/Onas-Audio-${TAG}-ios-arm64-unsigned.ipa \
  --version ${VERSION} \
  --tag ${TAG} \
  --build-number ${IOS_BUILD_NUMBER} \
  --repository ${GITHUB_REPOSITORY} \
  --output release-assets/apps.json
```

The script:
- Opens the IPA as a ZIP, reads `Payload/Runner.app/Info.plist` with `plistlib`, and exits non-zero unless `CFBundleShortVersionString == --version` and `CFBundleVersion == --build-number`.
- Uses `os.path.getsize` for `size` and today's UTC date (`YYYY-MM-DD`) for `date`.
- Emits AltSource fields:
  - Top level: `name`, `identifier` (`com.onas.onasApp.source`), `subtitle`, `iconURL` (`https://raw.githubusercontent.com/<owner>/<repo>/main/assets/brand/logo-icon-512.png`), `apps`.
  - App: `name`, `bundleIdentifier` (`com.onas.onasApp`), `developerName`, `subtitle`, `localizedDescription`, `iconURL`, `tintColor`, `category` (`entertainment`), `appPermissions` (`{"entitlements": [], "privacy": {}}`), `versions` with one entry.
  - Version entry: `version`, `buildVersion`, `date`, `localizedDescription` (release notes text), `downloadURL` (`https://github.com/<owner>/<repo>/releases/download/<tag>/<ipa-filename>`), `size`, `minOSVersion` (`15.0`).
- Omits `marketplaceID` and notarization-only fields so SideStore treats it as a classic AltSource.
- Supports `--release-notes-file` optional input; default text points to the GitHub Release page for that tag.

Why a Python script: `ubuntu-latest` has Python 3 preinstalled, `plistlib`/`zipfile` cover IPA validation with no dependencies, and the script is unit-testable without a macOS runner. Alternatives: inline bash (hard to validate binary plist and produce correct JSON), Node (extra dependency), macOS-only tooling (splits validation off the publish job).

### 4. Release body and README documentation

- Extend the `softprops/action-gh-release` body with the stable source URL and the `sidestore://source?url=...` one-click link, plus a note that LiveContainer requires importing the IPA manually.
- Add a Vietnamese "Cài đặt & cập nhật" section to `README.md` covering:
  - GitHub Releases downloads per platform.
  - iOS 15+: add the `apps.json` source in SideStore/AltStore (or use the one-click link), install from the source, then update from "My Apps"; note the IPA is unsigned and re-signed by the sideload tool.
  - LiveContainer: no source JSON support for guest apps; download the IPA from Releases and import it, re-importing on each update.

### 5. Verification

- Add `scripts/tests/test_generate_altstore_source.py` (stdlib `unittest`) building a temporary IPA ZIP with an `Info.plist`, asserting generated fields and non-zero exit on version/build mismatches.
- Add a step to the `flutter-test` job running the Python unit tests so PRs validate the generator before release tags.

## Risks / Trade-offs

- **Hash-derived iOS build number is not monotonic** -> AltStore/SideStore compare `version`/`buildVersion` for differences, not ordering, and the tag `version` always increases; documented as iOS-only and accepted.
- **AltStore Classic entitlement/privacy validation** may reject a source whose `appPermissions` differs from the IPA -> keep `appPermissions` empty to match the unsigned no-codesign build; verify with a real SideStore/AltStore install and adjust if the IPA reports extra entitlements.
- **`/releases/latest/download/apps.json` follows GitHub's "latest" release** -> do not mark iOS-capable releases as prereleases; versioned downloads remain available at `/releases/download/<tag>/apps.json` if needed.
- **Icon URL depends on the public `main` branch path** -> the brand asset path is stable; if the repo becomes private, switch `iconURL` to a release asset.
- **28-bit hash collisions** -> probability is negligible for release cadence, and every release changes the tag `version` anyway; only uniqueness versus the previous release matters for update detection.
- **LiveContainer guest updates stay manual** -> README states this clearly; in-app update checks are out of scope.
- **Multiple files changed** (workflow, generator, tests, README) -> generator tests run in PR CI and `publish-release` validates the IPA before uploading.

## Migration Plan

1. Merge workflow, script, tests, and README changes.
2. Next `v*` tag release automatically builds iOS with the commit-derived `CFBundleVersion` and publishes `apps.json`.
3. Users add `https://github.com/HoaPham98/Onas-Audio/releases/latest/download/apps.json` as a source in SideStore/AltStore once; subsequent releases appear as updates in "My Apps".
4. Rollback: revert the workflow/README/script commit. Existing installed apps and previously published releases are unaffected; already-published `apps.json` assets can be removed or superseded by a follow-up release.
