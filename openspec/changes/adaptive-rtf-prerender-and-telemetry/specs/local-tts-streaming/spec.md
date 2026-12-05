# Spec Delta: local-tts-streaming

## MODIFIED Requirements

### Requirement: Warm model and streaming session lifecycle
The backend SHALL load the `vieneu_v3_turbo` Q8_0 GGUF model and create a reusable `"streaming"` TTS session by attempting the platform GPU backend (`"vulkan"` on Windows/Linux/Android, `"metal"` on macOS/iOS) first and automatically falling back to `"cpu"` if GPU initialization fails, reporting the resolved `active_backend` in `EngineStatus` on a dedicated single synthesis worker without opening any host audio output device, and keeping the session warm across consecutive synthesis requests until reinitialized or shut down.

#### Scenario: Successful engine initialization
- **WHEN** `init_engine` is invoked with valid paths to `vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, and the voice directory containing `ref_codes.txt` and `speaker.emb.txt`
- **THEN** the backend initializes the `audiocpp` registry, model, and streaming session once using `"vulkan"`/`"metal"` (falling back to `"cpu"` if unavailable), populates `EngineStatus.active_backend`, loads the SEA-G2P dictionary, and transitions to ready state without requiring an audio output device

#### Scenario: Missing or invalid asset on initialization
- **WHEN** `init_engine` is invoked with a missing or unreadable model, dictionary, or voice file
- **THEN** initialization fails with a descriptive error message identifying the missing or invalid asset and leaves the backend in an uninitialized/error state without crashing

#### Scenario: Warm session reuse across requests
- **WHEN** a user submits a second synthesis request after the first request completes
- **THEN** the backend reuses the existing loaded model, streaming session, and voice prompt cache without reloading GGUF weights from disk
