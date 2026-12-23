# Design

## Context

See `proposal.md` for motivation. Current state and constraints that shape the approach:

- `crates/onas-core/Cargo.toml` pins `vipocket-phonemizer` to `tag = "v0.6.0"`. Upstream `v0.6.1` adds a transport-agnostic telemetry producer with zero new dependencies: `build_router_telemetry(raw_text, output, route, router, dict, kind, include_phonemes, note) -> Option<RouterTelemetryRecord>`, `RouterTelemetryRecord::to_jsonl()`, `TelemetrySink`, and `RouterTelemetryHub`. `RouterTelemetryKind::Trace` returns `None` on fast-path (`num_candidates == 0`); `build_router_telemetry` with `Some(dict)` computes `rule_disagree` by running `normalize_text_with_router(raw_text, dict, None)`, which is extra CPU work. Producer intentionally omits `ts`.
- `crates/onas-core/src/engine.rs::run_vipocket_synthesize_to_wav` already calls `phonemize_chunks_with_router(raw_text, dict, vocab, Some(router))` and discards `_route`; `dict` and `router` are in scope there.
- The Rust core exposes events through `EventSinks` (`status` / `metrics` callbacks), cloned into the single synth worker thread; `api.rs` bridges callbacks to FRB `StreamSink` (`subscribe_status`, `subscribe_metrics`). `run_synth_worker` is single-threaded per synth command (`synth_busy`).
- Dart accesses Rust through the abstract `SpeechEngineService` (`apps/onas_app/lib/services/speech_service.dart`), implemented by `FrbSpeechEngineService`; mocks exist for tests.
- Settings persist in the Drift `AppSettings` key-value table via `AudiobookRepository` (`PersistedAppSettings` + `saveX` methods); `main.dart` loads them before constructing controllers and passes callbacks (`onPolicyChanged: repo.saveSynthesisPolicy`, etc.).
- `VoicesEngineScreen` (`Engine & Cài đặt`) renders `_EngineTelemetryCard` and `PocHomeBody` only inside its developer-mode section (revealed by 7 version taps), alongside an optional `preRenderQueueController`. Controllers and screens receive dependencies through constructors from `main.dart` → `OnasApp` → `OnasShellScreen` → `VoicesEngineScreen`.
- Platform storage precedent: `TtsAssetManager` uses `getApplicationSupportDirectory()` everywhere and `getExternalStorageDirectory()` on Android (`com.onas.onas_app` → `/storage/emulated/0/Android/data/com.onas.onas_app/files/...`), with injectable providers for tests.
- Primary capture device is Android mobile; desktop is used for development and downstream processing. Android processes can be killed at any time; playback keeps the audio foreground service and main isolate alive.
- FRB generated files are committed and regenerated via `flutter_rust_bridge_codegen generate` (`flutter_rust_bridge.yaml` at repo root); `scripts/native_hash.py` includes `crates/onas-core/**`, `Cargo.lock`, and `frb_generated.dart`, so this change bumps `NATIVE_HASH`.

## Goals / Non-Goals

**Goals:**

- Keep the Rust producer minimal: emit canonical `v:1` JSONL lines only when capture is enabled and a Dart listener is registered; zero extra work when disabled (the default).
- Own `ts`, buffering, durability, segment rotation, enable state, and future transport entirely in Dart behind a `RouterTelemetrySink` boundary.
- Make local capture usable on Android (primary) and desktop through a persisted off-by-default toggle in `Engine & Cài đặt` developer tools, with segment files retrievable via `adb pull` or direct filesystem access.
- Preserve the canonical upstream `v:1` record schema so collected JSONL feeds the upstream active-learning tooling and later cloud upload without schema changes.

**Non-Goals:**

- Cloud upload, retry queues, consent dialogs, or any network transport (deferred; only the Dart sink boundary is laid down).
- `RouterTelemetryKind::Flag` (needs a user-facing pronunciation-report affordance and re-phonemization with `note`).
- Exposing `include_phonemes` in UI (the Rust setter accepts it, Dart passes `false` for now).
- Runtime deduplication in the app (deduplicate offline by `(router_sha, sha256(norm))` across merged segments/devices).
- Telemetry for VieNeu-TTS or changes to synthesis, cache keys, `audio.cpp` C ABI, `hook/build.dart`, or Drift schema.

## Decisions

### 1. Rust builds canonical JSONL and delivers it as a String over a dedicated FRB stream

- **Decision:** In `run_vipocket_synthesize_to_wav`, keep the returned `route` from `phonemize_chunks_with_router`. When `sinks.router_telemetry_active()` (enabled flag set **and** callback registered), call `build_router_telemetry(raw_text, &out, route.as_ref(), Some(router), Some(dict), RouterTelemetryKind::Trace, include_phonemes, None)` right after successful non-empty phonemization and pass `record.to_jsonl()` to `sinks.emit_router_telemetry(line)`. Extend `EventSinks` with `router_telemetry: Arc<Mutex<Option<RouterTelemetryCallback>>>` (`Arc<dyn Fn(String) + Send + Sync>`), `router_telemetry_enabled: Arc<AtomicBool>`, and `router_telemetry_include_phonemes: Arc<AtomicBool>`. Add `EngineManager::set_router_telemetry_enabled(enabled, include_phonemes)` and `set_router_telemetry_callback(cb)`. Expose FRB functions `set_router_telemetry_enabled(enabled: bool, include_phonemes: bool)` and `subscribe_router_telemetry(sink: StreamSink<String>)` mirroring `subscribe_metrics`.
- **Rationale:** Only Rust has `out`, `route`, `router`, and `dict`, and this placement matches upstream's producer semantics (record represents a routed utterance regardless of later synth outcome). Passing JSONL `String` keeps Dart decoupled from Rust record/enum types and preserves forward compatibility with `v:1`. The dedicated stream mirrors the proven `EventSinks` + `StreamSink` pattern whose `sink.add` is already called from the worker thread.
- **Alternative considered:** Piggyback `Option<String>` on `StreamingMetricsEvent`. Rejected because metrics drive `EngineTelemetryTracker` (`avgRTF`, playback policy) and mixing corpus lines into that event couples enablement and makes the metrics payload unbounded in size. Alternative of returning records via `synthesize_to_wav` would break existing FRB signatures and all tests/mocks.
- **Gating detail:** `build_router_telemetry` performs extra normalization for `rule_disagree`; checking `enabled && callback.is_some()` before calling it guarantees zero cost and zero behavior change when off (the release default).

### 2. Dart owns timestamps, parsing, and persistence; Rust never touches clocks or files

- **Decision:** `RouterTelemetryService` receives each `String` line, `jsonDecode`s it, skips non-object/malformed lines, sets `ts` to `DateTime.now().toUtc().toIso8601String()` (injectable clock for tests), re-encodes compact JSON, and hands the newline-terminated line to `RouterTelemetrySink.appendLine`.
- **Rationale:** Avoids adding `chrono`/`time` to `onas-core`, keeps the producer zero-dep as upstream intends, and lets desktop/mobile use platform clocks. `dart:convert` round-trips canonical numeric fields without loss (f32 shortest representations parse to the same double text), and the canonical schema explicitly offers `ts` as optional for the host to supply.
- **Alternative considered:** Rust sets `ts` with a hand-rolled RFC 3339 formatter. Rejected as unnecessary code in the core and less flexible for future host metadata.

### 3. Segment-file spool with size/day rotation and durable per-record append

- **Decision:** Implement `RouterTelemetrySink` with `LocalJsonlSegmentSink` (Dart, `lib/services/router_telemetry_sink.dart`):
  - Directory resolution: on Android, try `getExternalStorageDirectory()/telemetry`; on any failure or other platform, use `getApplicationSupportDirectory()/telemetry`. Providers and `isAndroid` are injectable like `TtsAssetManager` test hooks.
  - File names: `router-telemetry-<UTC yyyymmdd>-<NN>.jsonl`.
  - Rotation: before an append, compute the UTC date and byte size; rotate to the next sequence when the date changes or adding the line would exceed `maxSegmentBytes` (default 4 MiB). On startup/first write, discover existing current-day segments, append to the newest if it fits, otherwise start the next sequence so restarts do not overwrite or fragment.
  - Durability: serialize appends through an internal `Future` chain; append with `FileMode.append` + `flush: true`; catch I/O errors, record `lastError`, keep the queue alive, and allow the next record to retry. The service exposes stats (`segmentCount`, `totalBytes`, `directory`, `lastError`) via `ChangeNotifier`.
- **Rationale:** Mobile process death can happen any time; per-record durable append is cheap because records occur only on cache-miss synthesis (seconds apart). Segment rotation keeps files manageable for `adb pull`, manual deletion, and later cloud "upload segment then delete" semantics without redesign.
- **Alternative considered:** Single unbounded JSONL file. Rejected because transfer/retention on mobile and future upload cursors are simpler with segments. Deduplication is deliberately left offline: same text may be re-synthesized after cache eviction or on another device, and `(router_sha, sha256(norm))` is available in every record.

### 4. Persisted off-by-default toggle, surfaced in developer tools

- **Decision:** Add `routerTelemetryEnabled` (`bool`, default `false`) to `PersistedAppSettings` / `AudiobookRepository` (`_kRouterTelemetryEnabled = 'routerTelemetryEnabled'`, value `'true'`/`'false'`). `RouterTelemetryService` is constructed in `main.dart` with the speech service, local sink, and `onEnabledChanged: repo.saveRouterTelemetryEnabled`; if `settings.routerTelemetryEnabled` is true at startup it subscribes to the stream and enables Rust emission. Toggling calls Rust `set_router_telemetry_enabled(enabled, includePhonemes: false)`, manages the stream subscription (subscribe before enabling; disable Rust before cancelling), and persists the value. `VoicesEngineScreen` receives an optional `RouterTelemetryService?` and renders `_RouterTelemetryCard` inside the developer-mode section next to `_EngineTelemetryCard`: a `SwitchListTile` plus active/inactive status, segment count, total bytes, directory path, and error text, built via `ListenableBuilder`. The service also registers a `WidgetsBindingObserver` to `flush()` pending appends on pause/detach.
- **Rationale:** Mobile cannot conveniently use compile-time env vars, and a developer-mode section already exists for self-use diagnostics; existing widget tests that do not pass the service keep rendering unchanged. Off-by-default preserves the offline-only public experience and avoids writing book text unless explicitly enabled.
- **Alternative considered:** Compile-time `--dart-define` gate. Rejected because switching it on mobile requires custom builds and cannot be restored per device without rebuilding; toggle reuses existing `AppSettings` and UI conventions.

### 5. FRB/Dart boundaries and mockability

- **Decision:** Extend `SpeechEngineService` with `Future<void> setRouterTelemetryEnabled({required bool enabled, bool includePhonemes = false})` and `Stream<String> subscribeRouterTelemetry()`, implemented in `FrbSpeechEngineService` by calling the new `rust_api` functions. Regenerate FRB v2 bindings. Keep `RouterTelemetryService` and `LocalJsonlSegmentSink` constructor-injected with `SpeechEngineService`, path providers, clock, and segment size so unit tests run without native libraries or real storage.
- **Rationale:** Follows the existing mockito testing pattern (`SpeechEngineService` mocks) and keeps `main.dart` as composition root.

## Data Flow

```
Rust worker (run_vipocket_synthesize_to_wav)
  route = phonemize_chunks_with_router(text, dict, vocab, Some(router))
  if sinks.router_telemetry_active():
      rec = build_router_telemetry(text, &out, route, Some(router), Some(dict), Trace, false, None)
      emit(rec.to_jsonl())  --FRB StreamSink<String>-->  Dart main isolate
                                                          RouterTelemetryService
                                                            jsonDecode -> set "ts"
                                                            await sink.appendLine(json)
                                                              LocalJsonlSegmentSink
                                                                <dir>/router-telemetry-YYYYMMDD-NN.jsonl
                                                                (rotate at 4 MiB / UTC day, flush per line)
                                                            notify stats -> _RouterTelemetryCard
```

## Risks / Trade-offs

- **[Risk] `build_router_telemetry` adds normalization cost on the synth worker when enabled** → Mitigation: strictly gated by `enabled && callback.is_some()`, default off; record volume is bounded by cache-miss synthesis rate.
- **[Risk] Re-encoding JSON in Dart could alter numeric text formatting or drop unknown fields** → Mitigation: parse into `Map<String, dynamic>` and mutate only `ts`; add a Dart unit test asserting all canonical fields round-trip and `ts` is added.
- **[Risk] Android `Android/data` visibility and `getExternalStorageDirectory()` availability vary** → Mitigation: fallback to `getApplicationSupportDirectory()/telemetry`, surface actual directory path in status; `adb pull` works on the external app directory where available.
- **[Risk] Process kill or FRB stream backpressure may lose in-flight lines** → Mitigation: durable flush per append, serialized async queue, flush on lifecycle pause/detach; rare lost records are acceptable for active-learning telemetry, and offline dedup tolerates duplicates.
- **[Risk] Plaintext book content written to disk** → Mitigation: off by default, local-only, no network I/O, no record content in logs; toggle lives in developer tools and shows the storage path; users control retention by deleting segment files.
- **[Risk] `vipocket-phonemizer v0.6.1` bump and FRB additions change `NATIVE_HASH`** → Mitigation: expected; update `Cargo.lock`, regenerate committed FRB bindings, run `python scripts/native_hash.py --json`, and let Tier 1 CI rebuild all five native bundles.
- **[Risk] Multiple `subscribe_router_telemetry` callers overwrite the single callback** → Mitigation: `RouterTelemetryService` is the sole subscriber, created once in `main.dart`.

## Migration Plan

1. Bump `vipocket-phonemizer` to `tag = "v0.6.1"` (update `Cargo.lock`), add the gated producer/FRB API, and regenerate FRB bindings.
2. Add Dart service/sink/settings/UI wiring behind the off-by-default toggle.
3. Rollback: revert the Rust tag and FRB API plus Dart service; any existing local JSONL segment files remain harmless and can be deleted manually. No DB migration or asset invalidation is involved.
