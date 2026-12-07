# Spec Delta: local-tts-streaming

## MODIFIED Requirements

### Requirement: Warm model and streaming session lifecycle
The backend SHALL load the `vieneu_v3_turbo` Q8_0 GGUF model and create a reusable `"streaming"` TTS session on a dedicated single synthesis worker without opening any host audio output device, honoring the requested compute backend preference (`Cpu` by default, or `Gpu` for `"vulkan"`/`"metal"` with automatic fallback to `"cpu"` and a surfaced fallback reason when GPU initialization fails), clamping `threads >= 1`, reporting `active_backend` and `backend_fallback_reason` in `EngineStatus`, and keeping the session warm across consecutive synthesis requests until re-initialized or shut down.

#### Scenario: Successful engine initialization
- **WHEN** `init_engine` is invoked with valid paths to `vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, voice files, a positive thread count, and compute preference `Cpu`
- **THEN** the backend initializes the `audiocpp` registry, model, and streaming session directly on `"cpu"` without probing GPU, populates `EngineStatus.active_backend = Some("cpu")` with `backend_fallback_reason = None`, loads the SEA-G2P dictionary, and transitions to ready state

#### Scenario: GPU selection with automatic CPU fallback
- **WHEN** `init_engine` is invoked with compute preference `Gpu` and the platform GPU backend (`"vulkan"` or `"metal"`) fails to initialize
- **THEN** the backend falls back cleanly to `"cpu"`, populates `EngineStatus.active_backend = Some("cpu")` and `backend_fallback_reason` with the GPU error detail, and transitions to ready state

#### Scenario: Clean hot re-initialization on backend or thread change
- **WHEN** `init_engine` is invoked while an existing session is already loaded
- **THEN** the worker drops the previous session cleanly before creating the new session with the updated backend preference and thread count

#### Scenario: Missing or invalid asset on initialization
- **WHEN** `init_engine` is invoked with a missing or unreadable model, dictionary, or voice file
- **THEN** initialization fails with a descriptive error message identifying the missing or invalid asset and leaves the backend in an uninitialized/error state without crashing

#### Scenario: Warm session reuse across requests
- **WHEN** a user submits a second synthesis request after the first request completes
- **THEN** the backend reuses the existing loaded model, streaming session, and voice prompt cache without reloading GGUF weights from disk
