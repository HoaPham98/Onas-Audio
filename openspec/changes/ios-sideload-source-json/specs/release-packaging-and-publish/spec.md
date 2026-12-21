# Spec Delta

## ADDED Requirements

### Requirement: iOS Commit-Hash Build Number
For releases triggered by a `v*` tag or `workflow_dispatch`, the CI workflow SHALL derive the iOS build number from the first 7 hexadecimal characters of the release commit SHA converted to decimal and pass it to `flutter build ios` via `--build-number`. Android and desktop builds SHALL keep the `+N` build number from `apps/onas_app/pubspec.yaml`.

#### Scenario: iOS build uses commit-derived CFBundleVersion
- **WHEN** `build-ios` runs for a release commit
- **THEN** `flutter build ios` receives `--build-number` equal to the decimal value of the first 7 hex characters of `GITHUB_SHA` (for example SHA prefix `a1b2c3d` becomes `169552957`) and the packaged IPA's `CFBundleVersion` matches that value

#### Scenario: Non-iOS platforms keep pubspec build number
- **WHEN** `build-android`, `build-windows`, `build-linux`, or `build-macos` runs for the same release
- **THEN** it keeps the build number declared in `pubspec.yaml` and does not receive the commit-hash-derived iOS build number

### Requirement: iOS AltSource Repository JSON
When publishing a `v*` tag release, `publish-release` SHALL generate an AltSource-compatible `apps.json` and upload it as a GitHub Release asset. The document MUST contain a top-level `name`, a stable `identifier`, and an app entry with `bundleIdentifier` equal to `com.onas.onasApp`, plus a `versions` array whose first entry describes the release with `version`, `buildVersion`, `date`, `downloadURL`, `size`, and `minOSVersion`.

#### Scenario: Source JSON describes the latest release
- **WHEN** `publish-release` publishes tag `v<version>`
- **THEN** it produces `apps.json` whose first version entry has `version` equal to `<version>` (tag without leading `v`), `buildVersion` equal to the commit-hash-derived iOS build number, `downloadURL` pointing to `Onas-Audio-v<version>-ios-arm64-unsigned.ipa` in that release, `size` equal to the IPA byte length, and `minOSVersion` equal to `15.0`

#### Scenario: Stable source URL available
- **WHEN** the GitHub Release is published with `apps.json` attached
- **THEN** `https://github.com/<owner>/<repo>/releases/latest/download/apps.json` serves the source JSON for the latest release

### Requirement: AltSource Integrity Validation
The release workflow SHALL validate the generated `apps.json` against the packaged iOS IPA before publishing and MUST fail the release if the IPA's Info.plist version or build number does not match the source JSON values.

#### Scenario: Matching IPA passes validation
- **WHEN** the IPA's `CFBundleShortVersionString` equals the tag version and its `CFBundleVersion` equals the commit-hash-derived build number
- **THEN** `publish-release` attaches `apps.json` to the GitHub Release

#### Scenario: Mismatched IPA aborts release
- **WHEN** the IPA's `CFBundleShortVersionString` or `CFBundleVersion` differs from the values generated for `apps.json`
- **THEN** `publish-release` fails without publishing the GitHub Release

### Requirement: Release Notes iOS Sideload Instructions
The GitHub Release notes SHALL document how iOS users install and update the app, including the SideStore/AltStore source URL and the manual IPA import path for LiveContainer.

#### Scenario: Release body lists iOS update options
- **WHEN** a `v*` tag release is published
- **THEN** the release body includes the stable `apps.json` source URL for SideStore/AltStore and notes that LiveContainer users must import the unsigned IPA manually
