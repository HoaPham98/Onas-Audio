# local-tts-streaming Specification

## Purpose

Orchestrates in-process local Vietnamese/English streaming text-to-speech in the Tauri Rust backend by combining SEA-G2P phonemization, a warm VieNeu-TTS v3 Turbo Q8_0 session over C ABI FFI, native ring-buffered audio playback, and latency telemetry.

## Requirements

### Requirement: Warm model and streaming session lifecycle
The backend SHALL load the `vieneu_v3_turbo` Q8_0 GGUF model and create a reusable `"streaming"` TTS session on the CPU backend, keeping the session warm across consecutive synthesis requests until reinitialized or shut down.

#### Scenario: Successful engine initialization
- **WHEN** `init_engine` is invoked with valid paths to `vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, and the voice directory containing `ref_codes.txt` and `speaker.emb.txt`
- **THEN** the backend initializes the `audiocpp` registry, model, and streaming session once, loads the SEA-G2P dictionary, and transitions to ready state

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
- **WHEN** a synthesis request is constructed for playback
- **THEN** the request sets `reference_codes_file` and `speaker_embedding_file` to the configured Ngọc Huyền voice files (validated as 192 comma-separated floats for `speaker.emb.txt`)

#### Scenario: Reject empty or whitespace-only input
- **WHEN** `speak` is called with empty text or text that yields empty phonemes
- **THEN** the backend rejects the request with a validation error before starting C++ synthesis

### Requirement: Real-time native audio streaming and device adaptation
The backend SHALL execute synthesis on a dedicated worker thread, push incoming 80 ms stereo 48 kHz PCM frames into a lock-free ring buffer, and play them natively through the host audio device with sample-rate adaptation when the output device does not run at 48 kHz.

#### Scenario: Incremental playback before generation finishes
- **WHEN** `speak` starts for a multi-sentence input
- **THEN** the audio output stream begins playing the first buffered frames immediately upon arrival from the C ABI callback without waiting for the remaining sentences to finish generating

#### Scenario: Host audio device sample-rate or channel mismatch
- **WHEN** the Windows default audio output device negotiates a sample rate other than 48,000 Hz or a channel count other than 2
- **THEN** the audio player adapts the 48 kHz stereo PCM stream to the device stream format so playback pitch and speed remain accurate

#### Scenario: Single active synthesis serialization
- **WHEN** `speak` is invoked while an earlier synthesis worker is still active on the `audiocpp_session`
- **THEN** the backend prevents concurrent access to the non-thread-safe `audiocpp_session` handle (either rejecting with a busy error or stopping/draining cleanly before starting the new request)

### Requirement: Immediate stop and ring-buffer flush
The backend SHALL support stopping playback on demand by immediately silencing and flushing the native audio ring buffer so stale audio stops playing without delay.

#### Scenario: User stops playback during active streaming
- **WHEN** `stop` is invoked while frames are buffered or playing
- **THEN** the native audio player immediately flushes pending samples and outputs silence, and the UI state transitions to stopped/idle once the worker settles

### Requirement: Streaming performance and quality telemetry
The backend SHALL measure and emit streaming telemetry for each synthesis run, including Time-To-First-Audio (TTFA), total elapsed synthesis time, total generated audio duration, Real-Time Factor (RTF), emitted frame count, and audio buffer underrun count.

#### Scenario: Telemetry emitted during and at end of utterance
- **WHEN** a synthesis run produces its first 80 ms frame and subsequently completes
- **THEN** the backend emits TTFA in milliseconds upon first frame arrival and emits final totals (elapsed time, audio duration, RTF = elapsed / audio duration, frame count, underrun count) upon completion
