# Spec Delta

## MODIFIED Requirements

### Requirement: Background TTS engine auto-initialization on app launch
When the application launches with `TtsProviderMode.local` active and all required VieNeu-TTS v3 Turbo assets are already present on disk, the application SHALL automatically initialize the local TTS engine in the background without blocking UI startup or auto-downloading missing assets; when `TtsProviderMode.remoteOpenAi` is active, the application SHALL skip automatic local TTS engine initialization on launch to conserve device memory.

#### Scenario: Auto-initializing TTS when local assets are ready
- **WHEN** the application starts on mobile or desktop in `local` provider mode and `checkAssets` reports all 4 required files ready
- **THEN** the TTS engine initializes asynchronously in the background so playback starts without waiting for manual initialization in the Engine tab

#### Scenario: Skipping auto-initialization when assets are missing
- **WHEN** the application starts in `local` provider mode and one or more required TTS assets are missing on disk
- **THEN** the application does not start an automatic background download and leaves the engine uninitialized until the user triggers download

#### Scenario: Skipping auto-initialization when remote OpenAI mode is active
- **WHEN** the application starts with `TtsProviderMode.remoteOpenAi` persisted in `AppSettings`, even if local VieNeu-TTS assets are present on disk
- **THEN** the application does not initialize `onas-core` or load the local GGUF model into memory during startup
