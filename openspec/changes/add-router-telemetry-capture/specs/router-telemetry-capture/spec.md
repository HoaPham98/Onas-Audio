# Spec Delta

## Purpose

Captures ViPocket router telemetry locally for Active Learning: gated canonical `v:1` JSONL records produced by the Rust core, stamped and stored by the Dart app in durable rotated segment files, with a persisted off-by-default user toggle and a sink boundary that keeps future cloud upload Dart-only.

## ADDED Requirements

### Requirement: Gated canonical router telemetry production
When router telemetry capture is enabled, the Rust core SHALL build one canonical `v:1` `trace` record per routed ViPocket utterance and forward its JSONL line to the Dart host; when capture is disabled (the default) or no host listener is registered, it SHALL NOT build or emit any record.

#### Scenario: Capture disabled by default
- **WHEN** the engine synthesizes routed ViPocket text and host router telemetry capture is disabled
- **THEN** no telemetry line is built or delivered, and no additional rule-normalization work runs for telemetry

#### Scenario: Routed utterance produces a canonical trace record
- **WHEN** capture is enabled and a ViPocket synthesis run phonemizes text that yields router candidates
- **THEN** exactly one JSONL line is delivered containing schema `v = 1`, `kind = "trace"`, `router_sha`, `frontend_rev`, `text`, `norm`, `min_conf`, `rule_disagree`, `has_oov`, and a non-empty `decisions` array, without a producer-supplied `ts`

#### Scenario: Fast-path utterance produces no trace record
- **WHEN** capture is enabled and a ViPocket synthesis run phonemizes text that routes on the fast path with zero candidates
- **THEN** no trace record is delivered for that utterance

#### Scenario: Non-ViPocket engine emits no router telemetry
- **WHEN** capture is enabled and the active engine synthesizes with VieNeu-TTS rather than a ViPocket engine
- **THEN** no router telemetry record is delivered

### Requirement: Host-side timestamping and durable local JSONL spool
On receiving a telemetry line, the Dart host SHALL add a UTC RFC 3339 `ts` field, ensure the line is newline-terminated valid JSONL, and durably append it to a local segment file in the platform telemetry directory without blocking or failing synthesis.

#### Scenario: Record persisted with host timestamp
- **WHEN** the Dart host receives a valid telemetry JSONL line while capture is enabled
- **THEN** a line with the same canonical fields plus a UTC RFC 3339 `ts` is appended to the current segment file, and the file parses back as valid JSON objects

#### Scenario: Malformed line does not corrupt the spool
- **WHEN** the Dart host receives a line that is not valid JSON object text
- **THEN** the malformed line is not written to the segment file, capture stays active, and subsequent valid records are still persisted

#### Scenario: Storage write failure is surfaced without breaking playback
- **WHEN** appending to the telemetry segment fails (for example, storage is unavailable)
- **THEN** the capture status reports an error state, synthesis and playback continue normally, and later writes are retried

#### Scenario: Capture survives app restart
- **WHEN** the app is restarted with capture enabled and earlier segments already exist for the current UTC day
- **THEN** new records append to the newest existing current-day segment (or a new segment once full) and previously written records remain intact

### Requirement: Segmented telemetry files with rotation
The Dart host SHALL store telemetry in segment files named by UTC date and sequence under the platform telemetry directory (Android app-specific external files directory when available, otherwise application support directory), and SHALL rotate to a new segment when the active segment reaches the configured size limit or the UTC day changes.

#### Scenario: Size limit rotates to a new segment
- **WHEN** appending a record would exceed the configured segment size limit
- **THEN** the host closes the current segment and appends the record to a new segment file for the same UTC day with the next sequence number

#### Scenario: UTC day change rotates to a new segment
- **WHEN** a record arrives after the UTC date changes
- **THEN** the host writes it to a new segment file for the new UTC date with sequence `01`

### Requirement: Persisted capture toggle with off default
The app SHALL persist the router telemetry capture enabled state in app settings, default it to off, restore it at startup, and start or stop Rust emission and local persistence atomically when the setting changes.

#### Scenario: Fresh install defaults to off
- **WHEN** the app starts with no stored router telemetry setting
- **THEN** capture is off, Rust telemetry emission is disabled, and no telemetry files are written

#### Scenario: Enabling capture persists and activates on next launch
- **WHEN** the user enables router telemetry capture
- **THEN** the setting is saved, Rust emission is enabled for subsequent syntheses, records are persisted locally, and the enabled state is restored on the next app launch

#### Scenario: Disabling capture stops emission and preserves files
- **WHEN** the user disables router telemetry capture
- **THEN** the setting is saved, subsequent ViPocket syntheses emit no telemetry records, and previously written segment files remain on disk unchanged

### Requirement: Local-only capture without network transport
Router telemetry capture in this capability SHALL write only to the local filesystem and SHALL NOT perform any network upload, remote logging, or telemetry transmission.

#### Scenario: Capturing while offline performs no network I/O
- **WHEN** capture is enabled and the device has no network connectivity
- **THEN** routed utterances are still persisted to local segment files with no network requests attempted
