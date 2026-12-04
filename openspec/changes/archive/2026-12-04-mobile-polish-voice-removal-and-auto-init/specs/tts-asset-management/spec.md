# Spec Delta: tts-asset-management

## ADDED Requirements

### Requirement: Background TTS engine auto-initialization on app launch
When the application launches and all required VieNeu-TTS v3 Turbo assets are already present on disk, the application SHALL automatically initialize the local TTS engine in the background without blocking UI startup or auto-downloading missing assets.

#### Scenario: Auto-initializing TTS when local assets are ready
- **WHEN** the application starts on mobile or desktop and `checkAssets` reports all 4 required files ready
- **THEN** the TTS engine initializes asynchronously in the background so playback starts without waiting for manual initialization in the Engine tab

#### Scenario: Skipping auto-initialization when assets are missing
- **WHEN** the application starts and one or more required TTS assets are missing on disk
- **THEN** the application does not start an automatic background download and leaves the engine uninitialized until the user triggers download
