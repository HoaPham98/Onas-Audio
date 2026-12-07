# Spec Delta: local-tts-streaming

## MODIFIED Requirements

### Requirement: Warm model and streaming session lifecycle
The backend SHALL load the `vieneu_v3_turbo` Q8_0 GGUF model and create a reusable `"streaming"` TTS session using the best available compute backend (`"best"`, selecting Vulkan on Windows/Linux/Android or Metal on macOS/iOS) with automatic fallback to `"cpu"` if GPU backend initialization fails, on a dedicated single synthesis worker without opening any host audio output device, keeping the session warm across consecutive synthesis requests until reinitialized or shut down.

#### Scenario: Successful engine initialization
- **WHEN** `init_engine` is invoked with valid paths to `vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, and the voice directory containing `ref_codes.txt` and `speaker.emb.txt`
- **THEN** the backend initializes the `audiocpp` registry, model, and streaming session once using `"best"` (falling back to `"cpu"` if `"best"` fails), loads the SEA-G2P dictionary, and transitions to ready state without requiring an audio output device

#### Scenario: Missing or invalid asset on initialization
- **WHEN** `init_engine` is invoked with a missing or unreadable model, dictionary, or voice file
- **THEN** initialization fails with a descriptive error message identifying the missing or invalid asset and leaves the backend in an uninitialized/error state without crashing

#### Scenario: Warm session reuse across requests
- **WHEN** a user submits a second synthesis request after the first request completes
- **THEN** the backend reuses the existing loaded model, streaming session, and voice prompt cache without reloading GGUF weights from disk
