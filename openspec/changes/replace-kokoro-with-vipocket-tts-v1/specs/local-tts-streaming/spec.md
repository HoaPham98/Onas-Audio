# local-tts-streaming Delta Specification

## MODIFIED Requirements

### Requirement: Warm model and streaming session lifecycle
The backend SHALL load the selected local TTS engine on a dedicated single synthesis worker without opening any host audio output device: `VieNeuV3Turbo` (default cross-platform) loads the `vieneu_v3_turbo` Q8_0 GGUF model and creates a reusable `"streaming"` TTS session honoring the requested compute backend preference (`Cpu` by default, or `Gpu` for `"vulkan"`/`"metal"` with automatic fallback to `"cpu"` and a surfaced fallback reason when GPU initialization fails), while `ViPocketV1` (supported on Windows and Android via dynamic ONNX Runtime, replacing both `KokoroViWeb` and `KokoroViLite`) loads `vipocket_tts_v1_fp16.onnx` and the shared `sea_g2p.bin` dictionary. The backend SHALL clamp `threads >= 1`, report `active_backend`, `backend_fallback_reason`, `active_engine`, `active_voice`, and `sample_rate` (`48000` Hz for `VieNeuV3Turbo`, `24000` Hz for `ViPocketV1`) in `EngineStatus`, and keep the session warm across consecutive synthesis requests until re-initialized or shut down.

#### Scenario: Successful engine initialization
- **WHEN** `init_engine` is invoked with `VieNeuV3Turbo` and valid paths to `vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, voice files, a positive thread count, and compute preference `Cpu`
- **THEN** the backend initializes the `audiocpp` registry, model, and streaming session directly on `"cpu"` without probing GPU, populates `EngineStatus.active_backend = Some("cpu")`, `active_engine = VieNeuV3Turbo`, `sample_rate = 48000`, `backend_fallback_reason = None`, loads the SEA-G2P dictionary, and transitions to ready state

#### Scenario: Successful ViPocketV1 initialization on Windows or Android
- **WHEN** `init_engine_with_options` is invoked on Windows or Android with `LocalTtsEngineKind.ViPocketV1` and valid paths to `vipocket_tts_v1_fp16.onnx` and `sea_g2p.bin`
- **THEN** the backend loads `vipocket_tts_v1_fp16.onnx` via dynamic ONNX Runtime, loads `sea_g2p.bin` into the `vipocket-phonemizer` frontend, populates `EngineStatus.active_engine = ViPocketV1`, `active_voice = "vipocket_v1"`, `sample_rate = 24000`, `active_backend = Some("cpu")`, and transitions to ready state

#### Scenario: ViPocketV1 requested on unsupported platform
- **WHEN** `init_engine_with_options` is invoked with `LocalTtsEngineKind.ViPocketV1` on a platform without ONNX Runtime support (such as iOS or macOS)
- **THEN** initialization returns a descriptive unsupported-platform error without crashing

#### Scenario: GPU selection with automatic CPU fallback
- **WHEN** `init_engine` is invoked with `VieNeuV3Turbo`, compute preference `Gpu`, and the platform GPU backend (`"vulkan"` or `"metal"`) fails to initialize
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
When `ViPocketV1` is active, the backend SHALL run `vipocket_tts_v1_fp16.onnx` on the synthesis worker with `scales` (`[noise_scale, length_scale, noise_scale_w]`, defaulting to `[0.667, 1.0, 0.45]`), crossfade chunks, and atomically write 24,000 Hz mono 16-bit PCM WAVs with optional trailing silence while honoring cancellation and emitting telemetry.

#### Scenario: Synthesis with default recommended scales
- **WHEN** `synthesize_to_wav` runs on `ViPocketV1` without custom scale overrides
- **THEN** the ONNX session receives `scales = [0.667, 1.0, 0.45]` and writes a valid 24,000 Hz mono 16-bit PCM WAV atomically via `.wav.tmp`

#### Scenario: Synthesis with user-configured scales
- **WHEN** `synthesize_to_wav` or engine configuration specifies custom finite `noise_scale`, `length_scale`, and `noise_scale_w` values
- **THEN** the ONNX session receives those updated `scales` values and produces the corresponding 24,000 Hz mono WAV output
