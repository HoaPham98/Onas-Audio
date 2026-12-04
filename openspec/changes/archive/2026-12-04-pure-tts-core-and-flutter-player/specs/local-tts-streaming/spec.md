# Spec Delta

## REMOVED Requirements

### Requirement: Real-time native audio streaming and device adaptation
**Reason**: Native `cpal` audio output, ring buffering, and WSOLA playback move out of `onas-core` to the cross-platform Flutter `just_audio` layer so `onas-core` remains strictly a stateless 1x TTS synthesis engine.
**Migration**: Synthesize 1x WAV files via `synthesize_to_wav` and play them through `AudioPlayerBackend` (`JustAudioPlayerBackend` or `SoLoudPlayerBackend`).

### Requirement: Immediate stop and ring-buffer flush
**Reason**: `onas-core` no longer owns a native audio output stream or playback ring buffer.
**Migration**: Use `cancel_synthesis` to abort in-flight synthesis and discard unfinalized `.tmp` WAV files, and use `AudioPlayerBackend.pause()` or `AudioPlayerBackend.stop()` for audio output control.

## MODIFIED Requirements

### Requirement: Warm model and streaming session lifecycle
The backend SHALL load the `vieneu_v3_turbo` Q8_0 GGUF model and create a reusable `"streaming"` TTS session on the CPU backend on a dedicated single synthesis worker without opening any host audio output device, keeping the session warm across consecutive synthesis requests until reinitialized or shut down.

#### Scenario: Successful engine initialization
- **WHEN** `init_engine` is invoked with valid paths to `vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, and the voice directory containing `ref_codes.txt` and `speaker.emb.txt`
- **THEN** the backend initializes the `audiocpp` registry, model, and streaming session once, loads the SEA-G2P dictionary, and transitions to ready state without requiring an audio output device

#### Scenario: Missing or invalid asset on initialization
- **WHEN** `init_engine` is invoked with a missing or unreadable model, dictionary, or voice file
- **THEN** initialization fails with a descriptive error message identifying the missing or invalid asset and leaves the backend in an uninitialized/error state without crashing

#### Scenario: Warm session reuse across requests
- **WHEN** a user submits a second synthesis request after the first request completes
- **THEN** the backend reuses the existing loaded model, streaming session, and voice prompt cache without reloading GGUF weights from disk

### Requirement: SEA-G2P phonemization and Ngọc Huyền voice binding
The backend SHALL normalize and phonemize raw Vietnamese/English input text into SEA-G2P phonemes before creating each `audiocpp` request, and SHALL bind the configured Ngọc Huyền `ref_codes.txt` and PR #234 `speaker.emb.txt` options on the request.

#### Scenario: Raw Vietnamese and English text phonemization
- **WHEN** a synthesis request receives raw text containing Vietnamese words, numbers, dates, or English words
- **THEN** the backend converts the text to SEA-G2P phonemes using the `sea-g2p` library and `sea_g2p.bin` before passing the text to `audiocpp_request_set_text`

#### Scenario: Ngọc Huyền preset voice options applied
- **WHEN** a synthesis request is constructed for synthesis
- **THEN** the request sets `reference_codes_file` and `speaker_embedding_file` to the configured Ngọc Huyền voice files (validated as 192 comma-separated floats for `speaker.emb.txt`)

#### Scenario: Reject empty or whitespace-only input
- **WHEN** `synthesize_to_wav` is called with empty text or text that yields empty phonemes
- **THEN** the backend rejects the request with a validation error before starting C++ synthesis

### Requirement: Streaming performance and quality telemetry
The backend SHALL measure and emit synthesis telemetry for each run, including Time-To-First-Frame (`ttfa_ms`), total elapsed synthesis time, total generated audio duration, Real-Time Factor (RTF), emitted frame count, and phonemes preview.

#### Scenario: Telemetry emitted during and at end of utterance
- **WHEN** a synthesis run produces its first 80 ms frame and subsequently completes
- **THEN** the backend emits `ttfa_ms` upon first frame arrival and emits final totals (elapsed time, audio duration, RTF = elapsed / audio duration, frame count) upon completion

## ADDED Requirements

### Requirement: Atomic 1x WAV synthesis with optional trailing silence
The backend SHALL serialize 1x synthesis requests on a single synthesis worker, write mono 16-bit PCM WAV output to a `.wav.tmp` file with optional `trailing_pause_ms` zero-PCM appended before finalizing, atomically rename to the target `.wav` path on success, and discard `.tmp` files when cancelled via `cancel_synthesis`.

#### Scenario: Synthesize utterance with baked trailing silence
- **WHEN** `synthesize_to_wav` is called with valid text, output path, and `trailing_pause_ms > 0`
- **THEN** the backend writes 1x synthesized mono speech frames followed by `trailing_pause_ms` of zero-PCM silence, updates the WAV header, atomically renames `.wav.tmp` to `.wav`, and returns duration and byte-size metadata

#### Scenario: Cancelling synthesis discards partial output
- **WHEN** `cancel_synthesis` is invoked while a synthesis run is active
- **THEN** the worker ignores subsequent callbacks, deletes the unfinalized `.wav.tmp` file without creating the final `.wav` path, and returns ready for the next request

#### Scenario: Concurrent synthesis requests are serialized or rejected safely
- **WHEN** `synthesize_to_wav` is called while an earlier synthesis call is active on the non-thread-safe `audiocpp_session`
- **THEN** the backend rejects or serializes the concurrent call so `audiocpp_session` is never accessed from two threads simultaneously

### Requirement: Standalone chapter WAV merging and silence WAV generation
The backend SHALL provide pure-Rust WAV utilities to merge utterance WAV files and non-speakable silence gaps into a single atomic chapter WAV archive with segment millisecond offsets, and to write standalone mono 16-bit silence WAV files for timed pause segments.

#### Scenario: Merging utterances and standalone pauses without double silence
- **WHEN** `merge_chapter_wav` combines speakable utterance WAVs (with `pause_ms = 0` when trailing silence is already baked) and non-speakable pause entries (`wav_path = None`, `pause_ms > 0`)
- **THEN** it produces one atomic chapter WAV file and returns exact `[start_ms, end_ms]` offsets for every segment without duplicating trailing silence

#### Scenario: Creating reusable silence WAV file
- **WHEN** `write_silence_wav` is called with a positive `duration_ms` and sample rate
- **THEN** it writes an atomic mono 16-bit PCM WAV file containing zero samples of the requested duration
