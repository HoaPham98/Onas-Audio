# openai-remote-tts-streaming Specification

## Purpose
Enables weak or low-memory devices to offload speech synthesis to a user-configured OpenAI-compatible remote TTS endpoint with dynamic model/voice discovery, raw PCM HTTP streaming, and unified local WAV tee-caching.

## Requirements

### Requirement: Runtime TTS provider mode selection persisted in AppSettings
The application SHALL allow users to switch between `local` (offline VieNeu-TTS GGUF) and `remoteOpenAi` (OpenAI-compatible HTTP endpoint) in `VoicesEngineScreen`, persisting the active `TtsProviderMode`, endpoint URL, optional Bearer API key, selected model, selected voice, sample rate, and cached discovery lists in the `AppSettings` table.

#### Scenario: Saving and restoring remote OpenAI TTS configuration
- **WHEN** the user selects `remoteOpenAi`, enters a Base URL, optional API key, model, voice, and sample rate, and restarts the application
- **THEN** all configured fields and cached model/voice lists are restored from `AppSettings` without requiring network discovery before UI rendering

#### Scenario: Switching TTS provider mode stops active playback cleanly
- **WHEN** the user switches between `local` and `remoteOpenAi` while audio is playing or previewing
- **THEN** active playback and in-flight synthesis for the outgoing provider are cancelled cleanly and chapter cache/pin state refreshes for the active provider's voice namespace

### Requirement: OpenAI-compatible URL normalization and cross-platform HTTP transport
The remote TTS client SHALL normalize a user-provided Base URL (such as `https://api.example.com`, `https://api.example.com/v1`, or a full speech URL ending in `/v1/audio/speech` or `/v1/speech`) into models, voices, and speech endpoints, include `Authorization: Bearer <api-key>` only when an API key is non-empty, and use native Windows WinHTTP on Windows and standard HTTP elsewhere.

#### Scenario: Normalizing Base URL variants
- **WHEN** the user configures `https://api.example.com`, `https://api.example.com/v1/`, or `https://api.example.com/v1/audio/speech`
- **THEN** discovery targets `GET /v1/models` and `GET /v1/audio/voices` (falling back to `GET /v1/voices` on 404/405), and speech synthesis targets `POST /v1/audio/speech` (or the explicitly pasted `/v1/speech` path, falling back to `POST /v1/speech` on 404/405)

#### Scenario: Omitting Authorization header when API key is empty
- **WHEN** the user leaves the API key blank for an unauthenticated local or LAN server
- **THEN** HTTP requests omit the `Authorization` header

### Requirement: Dynamic model and voice discovery from remote endpoint
The remote TTS client SHALL query the configured endpoint's models and voices endpoints, parse standard OpenAI model lists (`data[].id` or `models[]`) and voice catalogs (`voices` or `data` arrays containing rich objects with `id`/`name`/`label` or plain string IDs, plus optional top-level `default`), and surface actionable errors on authentication or network failures.

#### Scenario: Fetching models and rich Vietnamese voice labels
- **WHEN** the user triggers endpoint discovery against a server returning `GET /v1/models` and `GET /v1/audio/voices`
- **THEN** the UI populates selectable model and voice lists displaying human-readable voice labels, defaults to the server's `default` voice when no valid selection exists, and caches the lists in `AppSettings`

#### Scenario: Handling authentication or unreachable endpoint errors
- **WHEN** discovery receives HTTP `401`/`403`, a non-2xx status, or a connection timeout
- **THEN** the UI displays a localized error message indicating authentication or connection failure without crashing or wiping previously valid settings

### Requirement: Chunked raw PCM speech streaming with sample alignment and cancellation
The remote TTS client SHALL request `POST /v1/audio/speech` (or `/v1/speech`) with `response_format: "pcm"`, `stream: true`, `stream_format: "audio"`, and `speed: 1.0`, omit `sample_rate` from the JSON payload when set to the default `24000 Hz` for strict OpenAI compatibility, respect `X-Sample-Rate` or `Content-Type` rate parameters if returned, align streamed chunks to 2-byte `s16le` sample boundaries, and abort the underlying HTTP stream immediately on cancellation.

#### Scenario: Streaming raw s16le PCM with odd-byte HTTP chunks
- **WHEN** the remote server streams `audio/pcm` chunks whose individual byte lengths are odd
- **THEN** the client buffers any trailing single byte until the next chunk arrives so downstream audio consumers receive only complete 16-bit PCM sample frames

#### Scenario: Aborting an active remote synthesis request
- **WHEN** the user stops playback, seeks to another utterance, or switches voices mid-stream
- **THEN** the active HTTP streamed response is closed immediately, partial `.wav.tmp` files are discarded, and no partial utterance is recorded in the cache

### Requirement: Unified remote tee-streaming WAV cache and voice preview
While streaming live remote PCM for an uncached utterance, the system SHALL tee-record mono 16-bit PCM (plus trailing silence padding) into an atomic `.wav` file recorded in `AudioCacheManager` under a namespaced `voiceId` (`remote:<endpointHash>:<model>:<voice>`), and SHALL support remote voice preview playback in `VoicesEngineScreen`.

#### Scenario: Isolating cached audio across remote endpoints, models, and voices
- **WHEN** utterances are cached from a remote endpoint using a specific Base URL, model, and voice
- **THEN** cache records are keyed by `remote:<endpointHash>:<model>:<voice>` so local offline caches and other remote configurations never collide and existing LRU eviction, chapter assembly, and pinning continue operating identically
