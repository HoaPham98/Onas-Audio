# Spec Delta: local-tts-streaming

## MODIFIED Requirements

### Requirement: Warm model and streaming session lifecycle
The backend SHALL load the selected platform-permitted local TTS engine on a dedicated single synthesis worker without opening any host audio output device. On desktop (`windows`, `linux`, `macos`), the backend SHALL support both `VieNeuV3Turbo` (`vieneu_v3_turbo` Q8_0 GGUF via `audio.cpp` honoring `Cpu` or `Gpu` `"vulkan"`/`"metal"` with automatic `"cpu"` fallback) and `ViPocketV1` (`vipocket_tts_v1_fp32.onnx` via ONNX Runtime + `sea_g2p.bin`). On mobile (`android`, `ios`), the backend SHALL support ONLY `ViPocketV1` (`vipocket_tts_v1_fp16.onnx` via ONNX Runtime + `sea_g2p.bin`) without linking `audio.cpp`, and SHALL reject any request to initialize `VieNeuV3Turbo` with a descriptive unsupported-platform error. The backend SHALL clamp `threads >= 1`, report `active_backend`, `backend_fallback_reason`, `active_engine`, `active_voice`, and `sample_rate` (`48000` Hz for `VieNeuV3Turbo`, `24000` Hz for `ViPocketV1`) in `EngineStatus`, and keep the session warm across consecutive synthesis requests until re-initialized or shut down.

#### Scenario: Successful engine initialization
- **WHEN** `init_engine` or `init_engine_with_options` is invoked on desktop (`windows`, `linux`, or `macos`) with `VieNeuV3Turbo`, valid paths to `vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, voice files, a positive thread count, and compute preference `Cpu`
- **THEN** the backend initializes the `audiocpp` registry, model, and streaming session directly on `"cpu"` without probing GPU, populates `EngineStatus.active_backend = Some("cpu")`, `active_engine = VieNeuV3Turbo`, `sample_rate = 48000`, `backend_fallback_reason = None`, loads the SEA-G2P dictionary, and transitions to ready state

#### Scenario: Successful ViPocketV1 initialization on desktop with FP32 model
- **WHEN** `init_engine_with_options` is invoked on `windows`, `linux`, or `macos` with `ViPocketV1` and valid paths to `vipocket_tts_v1_fp32.onnx` and `sea_g2p.bin`
- **THEN** the backend loads `vipocket_tts_v1_fp32.onnx` via ONNX Runtime, loads `sea_g2p.bin` into `vipocket-phonemizer`, populates `EngineStatus.active_engine = ViPocketV1`, `active_voice = "vipocket_v1"`, `sample_rate = 24000`, `active_backend = Some("cpu")`, and transitions to ready state

#### Scenario: Successful ViPocketV1 initialization on mobile with FP16 model
- **WHEN** `init_engine_with_options` is invoked on `android` or `ios` with `ViPocketV1` and valid paths to `vipocket_tts_v1_fp16.onnx` and `sea_g2p.bin`
- **THEN** the backend loads `vipocket_tts_v1_fp16.onnx` via ONNX Runtime (dynamic on Android, statically linked on iOS), loads `sea_g2p.bin` into `vipocket-phonemizer`, populates `EngineStatus.active_engine = ViPocketV1`, `active_voice = "vipocket_v1"`, `sample_rate = 24000`, `active_backend = Some("cpu")`, and transitions to ready state

#### Scenario: Rejecting VieNeuV3Turbo on mobile platforms
- **WHEN** `init_engine` or `init_engine_with_options` is invoked on `android` or `ios` with `VieNeuV3Turbo`
- **THEN** the backend rejects initialization with a descriptive unsupported-platform error indicating that mobile supports only `ViPocketV1` and leaves no `audio.cpp` dependency loaded

#### Scenario: GPU selection with automatic CPU fallback
- **WHEN** `init_engine` is invoked on desktop with `VieNeuV3Turbo`, compute preference `Gpu`, and the platform GPU backend (`"vulkan"` or `"metal"`) fails to initialize
- **THEN** the backend falls back cleanly to `"cpu"`, populates `EngineStatus.active_backend = Some("cpu")` and `backend_fallback_reason` with the GPU error detail, and transitions to ready state

#### Scenario: Clean hot re-initialization on backend or thread change
- **WHEN** `init_engine` or `init_engine_with_options` is invoked while an existing session is already loaded
- **THEN** the worker drops the previous session cleanly before creating the new session with the updated engine kind, backend preference, and thread count

#### Scenario: Missing or invalid asset on initialization
- **WHEN** `init_engine` or `init_engine_with_options` is invoked with a missing or unreadable model, dictionary, or voice file
- **THEN** initialization fails with a descriptive error message identifying the missing or invalid asset and leaves the backend in an uninitialized/error state without crashing

#### Scenario: Warm session reuse across requests
- **WHEN** a user submits a second synthesis request after the first request completes
- **THEN** the backend reuses the existing loaded model, session, and dictionary/voice state without reloading model weights from disk

### Requirement: SEA-G2P phonemization and Ngọc Huyền voice binding
When `VieNeuV3Turbo` is active on desktop (`windows`, `linux`, `macos`), the backend SHALL normalize and phonemize raw Vietnamese/English input text into SEA-G2P phonemes before creating each `audiocpp` request, and SHALL bind the configured Ngọc Huyền `ref_codes.txt` and PR #234 `speaker.emb.txt` options on the request.

#### Scenario: Raw Vietnamese and English text phonemization
- **WHEN** a desktop `VieNeuV3Turbo` synthesis request receives raw text containing Vietnamese words, numbers, dates, or English words
- **THEN** the backend converts the text to SEA-G2P phonemes using the `sea-g2p` library and `sea_g2p.bin` before passing the text to `audiocpp_request_set_text`

#### Scenario: Ngọc Huyền preset voice options applied
- **WHEN** a desktop `VieNeuV3Turbo` synthesis request is constructed
- **THEN** the request sets `reference_codes_file` and `speaker_embedding_file` to the configured Ngọc Huyền voice files (validated as 192 comma-separated floats for `speaker.emb.txt`)

#### Scenario: Reject empty or whitespace-only input
- **WHEN** `synthesize_to_wav` is called with empty text or text that yields empty phonemes
- **THEN** the backend rejects the request with a validation error before starting C++ synthesis

## ADDED Requirements

### Requirement: ViPocket-TTS v1 bilingual G2P phonemization
When `ViPocketV1` is active, the backend SHALL normalize and phonemize raw Vietnamese, English, and bilingual input text into chunked `vipocket-v1` token ID sequences using `vipocket-phonemizer` and the shared `sea_g2p.bin` dictionary before running ONNX inference.

#### Scenario: Bilingual Vietnamese and English text phonemization
- **WHEN** a `ViPocketV1` synthesis request receives Vietnamese, English, or code-switched text
- **THEN** the backend converts the text into one or more token ID chunks via `vipocket-phonemizer` without invoking external phonemizer binaries

#### Scenario: Reject empty or non-phonemizable input
- **WHEN** `synthesize_to_wav` is called on `ViPocketV1` with empty text or text yielding zero phoneme chunks
- **THEN** the backend rejects the request with a validation error before running ONNX Runtime inference

### Requirement: ViPocket-TTS v1 ONNX 1x WAV synthesis with configurable scales
When `ViPocketV1` is active, the backend SHALL execute the platform's ViPocket ONNX model (`vipocket_tts_v1_fp16.onnx` on mobile, `vipocket_tts_v1_fp32.onnx` on desktop) on the synthesis worker with `scales` (`[noise_scale, length_scale, noise_scale_w]`, defaulting to `[0.667, 1.0, 0.45]`), crossfade chunks, and atomically write 24,000 Hz mono 16-bit PCM WAVs with optional trailing silence while honoring cancellation and emitting telemetry.

#### Scenario: Synthesis with default recommended scales
- **WHEN** `synthesize_to_wav` runs on `ViPocketV1` without custom scale overrides
- **THEN** the ONNX session receives `scales = [0.667, 1.0, 0.45]` and writes a valid 24,000 Hz mono 16-bit PCM WAV atomically via `.wav.tmp`

#### Scenario: Synthesis with user-configured scales
- **WHEN** `synthesize_to_wav` or engine configuration specifies custom finite `noise_scale`, `length_scale`, and `noise_scale_w` values
- **THEN** the ONNX session receives those updated `scales` values and produces the corresponding 24,000 Hz mono WAV output
