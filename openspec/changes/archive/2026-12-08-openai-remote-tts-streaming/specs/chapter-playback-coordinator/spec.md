# Spec Delta

## MODIFIED Requirements

### Requirement: Automatic engine readiness and sequential chapter playback
The playback coordinator SHALL automatically ensure readiness for the active TTS provider when Play is triggered—initializing the local VieNeu-TTS engine when `TtsProviderMode.local` is active or validating the remote endpoint and model configuration when `TtsProviderMode.remoteOpenAi` is active—play speakable chapter utterances in order, and advance automatically to the next chapter upon completion.

#### Scenario: Pressing Play from cold engine state
- **WHEN** the user activates Play in `local` mode on an unloaded TTS engine
- **THEN** the coordinator initializes the local engine using the active asset configuration and starts streaming the current sentence without requiring manual initialization

#### Scenario: Pressing Play in remote mode without valid endpoint configuration
- **WHEN** the user activates Play in `remoteOpenAi` mode while Base URL or model is unconfigured
- **THEN** the coordinator surfaces an actionable configuration prompt directing the user to `Engine & Cài đặt` instead of initializing local GGUF assets or failing with an unhandled network exception

#### Scenario: Advancing automatically across chapter boundaries
- **WHEN** playback completes the final utterance of the current chapter and another chapter follows
- **THEN** playback loads the next chapter's utterances and continues seamlessly while updating saved reading progress

## ADDED Requirements

### Requirement: Live tee-streaming playback and cache parity in remote OpenAI mode
When `TtsProviderMode.remoteOpenAi` is active and the target starting utterance is uncached, `ChapterPlaybackCoordinator` SHALL stream live `s16le` PCM chunks directly into `SoLoudPlayerBackend` while tee-recording the utterance into `AudioCacheManager` under the namespaced remote `voiceId`, and SHALL synthesize lookahead prefetch (`N = 2`) and `PreRenderQueueController` chapters into `.wav` caches using the same remote client and `AudioCacheManager` pipeline.

#### Scenario: Playing an uncached remote chapter from the first sentence
- **WHEN** playback begins on an uncached chapter in `remoteOpenAi` mode
- **THEN** the first utterance streams PCM directly into `SoLoudPlayerBackend` for immediate playback while writing `.wav.tmp` -> `.wav` to `AudioCacheManager` in parallel, and subsequent lookahead utterances are fetched into `.wav` cache and appended gaplessly to the playback queue

#### Scenario: Replaying, seeking, and pre-rendering cached remote chapters
- **WHEN** utterances or assembled `chapter.wav` archives are already cached for the active remote `voiceId`
- **THEN** replay, `±15s` seek, chapter archive assembly, pinning, and `PreRenderQueueController` offline queueing operate directly from disk without invoking remote TTS API requests

### Requirement: Dynamic provider-scoped voice selection in PlayerController
`PlayerController` and the player voice selection sheet SHALL surface the active provider's voice list—`kOnasVoicePresets` in `local` mode and discovered remote voices (showing `label` or `name`/`id`) in `remoteOpenAi` mode—and resolve the matching cache `voiceId` consistently across playback, pinning, and pre-rendering.

#### Scenario: Selecting a remote voice inside the Reader player sheet
- **WHEN** the user opens the voice selector in `FullPlayerView` while `remoteOpenAi` mode is active and picks a discovered remote voice
- **THEN** `PlayerController` persists the selected remote voice to `AppSettings`, switches the active remote `voiceId`, refreshes chapter pin status, and restarts active playback with the newly selected voice
