# Proposal

## Why

`vipocket-phonemizer v0.6.1` adds a transport-agnostic router telemetry producer (`TelemetrySink`, `RouterTelemetryHub`, `build_router_telemetry`, canonical `v:1` JSONL) designed for Active Learning on the embedded VPRT v1 `MicroRouter`, but `crates/onas-core` still pins `v0.6.0` and discards the `RouteResult` returned by `phonemize_chunks_with_router`, so no router decisions, confidences, or rule disagreements are ever captured. The author primarily listens on mobile (Android) and develops on desktop, and wants local-only capture now — with the storage/transport path in Dart so that uploading the same canonical records to cloud storage can be added later without touching Rust.

## What Changes

- **Bump `vipocket-phonemizer` to `v0.6.1` and emit router telemetry from the ViPocket synthesis path**:
  - Bump the `vipocket-phonemizer` tag in `crates/onas-core/Cargo.toml` (`Cargo.lock` updated) — no new crate dependencies.
  - In `run_vipocket_synthesize_to_wav`, retain the `RouteResult` from `phonemize_chunks_with_router` and, only when telemetry is enabled by the host, build a canonical `v:1` `RouterTelemetryRecord` via `build_router_telemetry(..., RouterTelemetryKind::Trace, include_phonemes, None)` and forward `record.to_jsonl()` through a dedicated FRB `StreamSink<String>`.
  - Add FRB-faced controls `set_router_telemetry_enabled(enabled, include_phonemes)` and `subscribe_router_telemetry(...)`, following the existing `EventSinks` pattern used by status/metrics; when disabled (default) no record is built and no extra normalization work runs.
- **Own buffering, timestamps, persistence, and future transport in Dart**:
  - Add an abstract `SpeechEngineService` surface for subscribing to router telemetry and toggling capture (mockable in tests like `subscribeMetrics`).
  - Add a `RouterTelemetryService` that parses each JSONL line, inserts a host-supplied UTC `ts`, and appends durable, size/day-rotated segment files under the platform telemetry directory (Android app-specific external files dir, desktop application support dir).
  - Keep a `RouterTelemetrySink` interface so a cloud upload sink can be added later in Dart alone, without changing the Rust producer.
- **User-facing capture toggle (default off)**:
  - Persist `routerTelemetryEnabled` (and optional `includePhonemes`) in the `AppSettings` key-value table, and surface a capture toggle + status (state, segment count/total size, path) in `Engine & Cài đặt` (`VoicesEngineScreen`).
  - Restore capture on app startup when the persisted toggle is enabled; flush pending writes on app lifecycle pause/detach.
- **Local-only in this change**: no network upload, no consent dialog, no cloud endpoint. Platform is the author's own devices (desktop + Android) while keeping the default-off behavior safe for public builds.

## Capabilities

### New Capabilities

- `router-telemetry-capture`: Gated production of canonical `v:1` ViPocket router telemetry records, FRB delivery to Dart, Dart-owned timestampping and durable segmented local JSONL storage, settings-persisted enable/disable state, and a sink boundary that keeps future cloud upload Dart-only.

### Modified Capabilities

- `flutter-streaming-ui`: `VoicesEngineScreen` (`Engine & Cài đặt`) gains a router-telemetry capture toggle with status/path readout, persisted across restarts and defaulting to off.

## Impact

- **OKF References**: Aligns with [knowledge/architecture/monorepo-flutter-rust.md](../../../knowledge/architecture/monorepo-flutter-rust.md) and [knowledge/devops/cicd-native-assets.md](../../../knowledge/devops/cicd-native-assets.md). `knowledge/log.md` will be updated after implementation and verification.
- **Architecture & C ABI Contracts**: **No** changes to `audio.cpp` C ABI (`>= 0.5.0`), `hook/build.dart`, or Drift schema. FRB bindings are regenerated for the new telemetry stream/toggle API. `NATIVE_HASH` changes because `crates/onas-core/Cargo.toml`, `Cargo.lock`, and Rust sources change, triggering Tier 1 native bundle rebuilds across the 5 targets. No new Rust or Flutter dependencies are introduced.
- **Affected Code**:
  - `crates/onas-core/Cargo.toml`, `Cargo.lock`, `crates/onas-core/src/engine.rs`, `crates/onas-core/src/api.rs`, `crates/onas-core/src/frb_generated.rs`
  - `apps/onas_app/lib/src/rust/` (regenerated bindings), `lib/services/speech_service.dart`, new router telemetry service/sink files, `lib/data/audiobook_repository.dart`, `lib/data/onas_database.dart` settings accessors, `lib/main.dart`
  - `apps/onas_app/lib/screens/voices_engine_screen.dart`
  - Rust and Flutter unit/widget tests for telemetry gating, FRB stream, spool rotation/durability, settings persistence, and the settings toggle.
- **Data & Privacy**: Local-only plaintext JSONL containing user utterance `text`/`norm` and router decisions; no network transport in this change. Segment files are self-contained and can be pulled from Android via `adb pull` or read directly on desktop.
