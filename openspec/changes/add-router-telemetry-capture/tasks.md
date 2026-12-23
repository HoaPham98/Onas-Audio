# Tasks

## 1. Rust Producer and FRB Boundary

- [x] 1.1 Bump `vipocket-phonemizer` to `tag = "v0.6.1"` in `crates/onas-core/Cargo.toml` and refresh `Cargo.lock`; verify `cargo check --manifest-path crates/onas-core/Cargo.toml` resolves `v0.6.1` with no new crate dependencies.
- [x] 1.2 Extend `EventSinks` and `EngineManager` (`crates/onas-core/src/engine.rs`) with router telemetry enabled/include-phonemes flags and a JSONL callback, gating record building and emission behind `enabled && callback.is_some()`; add Rust unit tests for default-disabled, enabled-without-callback, and enabled-with-callback gating.
- [x] 1.3 In `run_vipocket_synthesize_to_wav`, retain the `RouteResult` from `phonemize_chunks_with_router` and, when telemetry is active, emit `build_router_telemetry(..., RouterTelemetryKind::Trace, false, None)?.to_jsonl()` after successful non-empty phonemization; add a Rust unit test with the embedded router asserting a routed utterance produces a canonical `v:1` trace line (no `ts`, non-empty `decisions`) while a fast-path utterance emits none.
- [x] 1.4 Expose `set_router_telemetry_enabled(enabled, include_phonemes)` and `subscribe_router_telemetry(StreamSink<String>)` in `crates/onas-core/src/api.rs` mirroring `subscribe_metrics`, then regenerate FRB v2 bindings with `flutter_rust_bridge_codegen generate`; verify `cargo check --manifest-path crates/onas-core/Cargo.toml --tests` and `dart analyze` in `apps/onas_app` pass.
- [x] 1.5 Run group verification: `cargo test --manifest-path crates/onas-core/Cargo.toml`, `dart analyze` (`apps/onas_app`), and `python scripts/native_hash.py --json`; verify tests pass and record the updated `NATIVE_HASH`.

## 2. Dart Settings, Sink, and Service

- [x] 2.1 Add persisted `routerTelemetryEnabled` (default `false`) to `PersistedAppSettings` and `AudiobookRepository` (key `routerTelemetryEnabled`, load/save helpers) in `apps/onas_app/lib/data/audiobook_repository.dart`; add repository tests covering default-off and true/false round-trip, and verify with `ONAS_SKIP_NATIVE_BUILD=1 flutter test --no-pub -j 2 test/audiobook_repository_test.dart`.
- [x] 2.2 Extend `SpeechEngineService` / `FrbSpeechEngineService` with `setRouterTelemetryEnabled({required bool enabled, bool includePhonemes = false})` and `Stream<String> subscribeRouterTelemetry()` backed by the new FRB functions, and update generated test mocks; verify `dart analyze` and `ONAS_SKIP_NATIVE_BUILD=1 flutter test --no-pub -j 2 test/synthesis_scheduler_test.dart test/tts_controller_test.dart`.
- [x] 2.3 Implement `RouterTelemetrySink` and `LocalJsonlSegmentSink` in `apps/onas_app/lib/services/router_telemetry_sink.dart` with injectable support/external directory providers, clock, and segment size limit (4 MiB default): Android external app files `telemetry/` with application-support fallback, `router-telemetry-<UTC yyyymmdd>-<NN>.jsonl` naming, size/day rotation, restart continuation, serialized durable append with flush, error capture, and stats. Add `apps/onas_app/test/router_telemetry_sink_test.dart` covering naming, size rotation, day rotation, restart continuation, write-error status, and stats; verify with `ONAS_SKIP_NATIVE_BUILD=1 flutter test --no-pub -j 2 test/router_telemetry_sink_test.dart`.
- [x] 2.4 Implement `RouterTelemetryService` in `apps/onas_app/lib/services/router_telemetry_service.dart` (ChangeNotifier) with restore-from-setting, enable/disable ordering (subscribe then enable Rust; disable Rust then cancel), UTC `ts` injection via `jsonDecode`/`jsonEncode`, malformed-line skip, sink error surfacing, stats exposure, and lifecycle `flush()` on pause/detach. Add `apps/onas_app/test/router_telemetry_service_test.dart` covering timestamping, malformed line skip, enable/disable calls, persisted callback, restore, and error status; verify with `ONAS_SKIP_NATIVE_BUILD=1 flutter test --no-pub -j 2 test/router_telemetry_service_test.dart`.
- [x] 2.5 Run group verification: `dart analyze` and `ONAS_SKIP_NATIVE_BUILD=1 flutter test --no-pub -j 2 test/audiobook_repository_test.dart test/router_telemetry_sink_test.dart test/router_telemetry_service_test.dart`; confirm all pass.

## 3. UI Toggle and App Wiring

- [x] 3.1 Add an optional `routerTelemetryService` parameter to `VoicesEngineScreen` and render `_RouterTelemetryCard` inside the developer-tools section (7-tap developer mode) with a `SwitchListTile`/toggle, active/inactive status, segment count, total bytes, directory path, and error state; extend `apps/onas_app/test/vipocket_voices_engine_ui_test.dart` to cover toggle persistence, status/path display, error display, and `375dp`/`2.0x` layout with semantics; verify with `ONAS_SKIP_NATIVE_BUILD=1 flutter test --no-pub -j 2 test/vipocket_voices_engine_ui_test.dart`.
- [x] 3.2 Wire the service in `apps/onas_app/lib/main.dart` → `OnasApp` → `OnasShellScreen` → `VoicesEngineScreen`: construct `RouterTelemetryService` with `FrbSpeechEngineService` (via `SpeechEngineService`), `LocalJsonlSegmentSink`, and `repo.saveRouterTelemetryEnabled`, restore initial enabled state, and flush/dispose on app detach; update affected widget-test constructors without breaking existing tests; verify `dart analyze` and `ONAS_SKIP_NATIVE_BUILD=1 flutter test --no-pub -j 2 test/responsive_shell_test.dart test/poc_home_screen_test.dart`.
- [ ] 3.3 Manual device smoke: run on Android (primary) and desktop, enable the capture toggle via developer tools, synthesize routed and fast-path ViPocket text, confirm only routed utterances write JSONL with UTC `ts`, a segment appears under `<external app files>/telemetry/` (or support fallback), `adb pull` retrieves it on Android, and disabling stops further writes while preserving existing segments.
- [x] 3.4 Run group verification: `dart analyze` and `ONAS_SKIP_NATIVE_BUILD=1 flutter test --no-pub -j 2`; confirm all Flutter tests pass.

## 4. Integration Verification and Knowledge Update

- [x] 4.1 Run full cross-cutting verification: `cargo test --manifest-path crates/onas-core/Cargo.toml`, `dart analyze` (`apps/onas_app`), `ONAS_SKIP_NATIVE_BUILD=1 flutter test --no-pub -j 2`, and `python scripts/native_hash.py --json`; confirm no network dependencies were added and record the final `NATIVE_HASH`.
- [x] 4.2 Update `knowledge/log.md` with the `vipocket-phonemizer v0.6.1` bump, new FRB telemetry APIs, Dart telemetry service/sink paths, toggle behavior, verification results, and `NATIVE_HASH`.

## Workflow follow-up

- Archive the change after all tasks and verification pass.
- Verify the archived specs include `router-telemetry-capture` and the updated `flutter-streaming-ui` requirement.
