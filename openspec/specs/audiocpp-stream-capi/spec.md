# audiocpp-stream-capi Specification

## Purpose

Exposes a real-time stream event callback on the `audio.cpp` C ABI so in-process embedders receive incremental audio frames during synchronous text-to-speech streaming without waiting for full utterance completion.

## Requirements

### Requirement: Stream event callback registration
The `audio.cpp` C ABI SHALL provide an entry point `audiocpp_stream_set_event_callback` on a streaming session that registers or clears a caller-provided callback and opaque `user_data` pointer.

#### Scenario: Register callback on a valid streaming session
- **WHEN** a caller passes a valid streaming `audiocpp_session`, a non-NULL callback pointer, and an opaque `user_data` pointer to `audiocpp_stream_set_event_callback`
- **THEN** the call returns `AUDIOCPP_OK` and stores the callback and `user_data` on that session

#### Scenario: Clear callback with NULL
- **WHEN** a caller passes a valid streaming `audiocpp_session` and a `NULL` callback pointer to `audiocpp_stream_set_event_callback`
- **THEN** the call returns `AUDIOCPP_OK` and clears any previously registered stream event sink on that session

#### Scenario: Reject NULL session or non-streaming session
- **WHEN** a caller invokes `audiocpp_stream_set_event_callback` with a `NULL` session handle or a session created in `"offline"` mode
- **THEN** the call returns `AUDIOCPP_ERR_INVALID_ARGUMENT` and populates `audiocpp_last_error()`

### Requirement: Incremental frame delivery during streaming execution
When a stream event callback is registered on a streaming TTS session, `audiocpp_stream_start` SHALL invoke the callback synchronously for each produced audio frame or inter-chunk pause buffer as soon as it is decoded.

#### Scenario: Receive 80 ms PCM frames before utterance completes
- **WHEN** `audiocpp_stream_start` executes for a `vieneu_v3_turbo` streaming session with a registered callback
- **THEN** the callback is invoked incrementally with an `audiocpp_event` carrying 48 kHz stereo float PCM samples for each decoded 80 ms frame (and any seam pause silence) before `audiocpp_stream_start` returns

#### Scenario: Borrowed event lifetime within callback
- **WHEN** the callback reads audio samples via `audiocpp_event_as_result` and `audiocpp_result_audio` during the callback invocation
- **THEN** the returned sample buffer and metadata remain valid for the duration of that callback invocation without requiring the callback to free the `audiocpp_event`

#### Scenario: Final stream completion preserves existing pull contract
- **WHEN** `audiocpp_stream_start` returns `AUDIOCPP_OK` after delivering all frames via the callback
- **THEN** calling `audiocpp_stream_finish` succeeds and returns the complete final `audiocpp_result` without breaking existing pull-based streaming callers

### Requirement: C ABI versioning and symbol export hygiene
Adding the stream event callback SHALL increment the C ABI minor version without breaking existing callers and SHALL keep the shared library export surface restricted to declared `audiocpp_*` symbols.

#### Scenario: ABI minor version reflects new entry point
- **WHEN** a caller queries `audiocpp_abi_version()` on the updated library
- **THEN** the major version remains `0` and the minor version is at least `5`

#### Scenario: Export surface contains only public C ABI symbols
- **WHEN** the C API export check runs for the built `audiocpp` shared library and symbol lists (`audiocpp.map` and `audiocpp.symbols`)
- **THEN** `audiocpp_stream_set_event_callback` is exported and zero non-`audiocpp_*` symbols are leaked
