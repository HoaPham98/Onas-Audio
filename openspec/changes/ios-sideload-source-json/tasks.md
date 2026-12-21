# Tasks

## 1. AltSource Generator Script

- [x] 1.1 Create `scripts/generate_altstore_source.py` (stdlib only) accepting `--ipa`, `--version`, `--tag`, `--build-number`, `--repository`, `--output`, and optional `--release-notes-file`; emit AltSource JSON per `design.md` and exit non-zero when the IPA `Info.plist` `CFBundleShortVersionString`/`CFBundleVersion` mismatch. Verify with `python scripts/generate_altstore_source.py --help`.
- [x] 1.2 Add `scripts/tests/test_generate_altstore_source.py` using `unittest` with a temporary IPA ZIP: assert generated app/version fields (`bundleIdentifier`, `version`, `buildVersion`, `downloadURL`, `size`, `minOSVersion`) and assert non-zero exit for version/build mismatches. Verify with `python -m unittest discover -s scripts/tests -p "test_*.py"`.

## 2. Release Workflow Integration

- [x] 2.1 Update `check-native-cache` in `.github/workflows/app-ci-release.yml` to compute `ios_build_number` as `int(GITHUB_SHA[0:7], 16)` and output `ios_build_number_arg="--build-number=${ios_build_number}"`. Verify the workflow diff references both outputs and matches the formula in `design.md`.
- [x] 2.2 Pass `ios_build_number_arg` to `flutter build ios` in `build-ios` only; leave `build-android`, `build-windows`, `build-linux`, and `build-macos` build-number behavior unchanged. Verify by inspecting the workflow diff and checking `build_name_arg` remain untouched for non-iOS jobs.
- [x] 2.3 In `publish-release`, invoke `scripts/generate_altstore_source.py` with the packaged iOS IPA and `needs.check-native-cache.outputs.ios_build_number` before `SHA256SUMS.txt` is computed, so `apps.json` is included in `release-assets/`. Verify by running the generator against the fixture IPA and confirming `apps.json` is listed by the checksum step command.
- [x] 2.4 Update the `publish-release` release body to include the stable source URL (`https://github.com/${{ github.repository }}/releases/latest/download/apps.json`), the `sidestore://source?url=...` one-click link, and a note that LiveContainer requires manual IPA import. Verify the rendered body text contains both links and the LiveContainer note.

## 3. Generator Tests in PR CI

- [x] 3.1 Add a step to the `flutter-test` job in `.github/workflows/app-ci-release.yml` running `python -m unittest discover -s scripts/tests -p "test_*.py"`. Verify the step name/command in the workflow diff and run the same command locally.

## 4. README Sideloading Instructions

- [x] 4.1 Add a Vietnamese "Cài đặt & cập nhật" section to `README.md` documenting: GitHub Releases download assets; iOS 15+ SideStore/AltStore source URL and `sidestore://` link, install-from-source and "My Apps" update flow, unsigned IPA re-signing; LiveContainer manual IPA import/re-import update flow. Verify every URL and asset filename matches the workflow outputs (`apps.json`, `Onas-Audio-v<version>-ios-arm64-unsigned.ipa`).

## 5. Integration Verification

- [x] 5.1 Run the generator unit tests (`python -m unittest discover -s scripts/tests -p "test_*.py"`) and validate the change (`openspec validate ios-sideload-source-json --strict`). Verify both commands pass.
- [x] 5.2 Confirm the diff touches only `.github/workflows/app-ci-release.yml`, `scripts/generate_altstore_source.py`, `scripts/tests/test_generate_altstore_source.py`, and `README.md`; run `cargo test` (repo root) and, with `ONAS_SKIP_NATIVE_BUILD=1` in `apps/onas_app`, `dart analyze` and `flutter test` to confirm no regressions.

## Workflow follow-up

- Push the next `v*` tag after merge and verify the release contains `apps.json` and that `https://github.com/HoaPham98/Onas-Audio/releases/latest/download/apps.json` resolves.
- Test adding the source in SideStore/AltStore on a device and verify an update appears in "My Apps"; adjust `appPermissions` only if the sideloader reports a mismatch.
- Update `knowledge/log.md` with the verified release-pipeline change, then archive the change.
