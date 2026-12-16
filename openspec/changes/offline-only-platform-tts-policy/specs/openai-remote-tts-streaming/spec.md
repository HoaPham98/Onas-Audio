# Spec Delta: openai-remote-tts-streaming

## REMOVED Requirements

### Requirement: Runtime TTS provider mode selection persisted in AppSettings
**Reason**: Onas Audio is strictly an offline, on-device audiobook application; the temporary OpenAI-compatible remote TTS provider mode is removed in favor of on-device synthesis (`ViPocketV1` on mobile; `VieNeuV3Turbo` and `ViPocketV1` on desktop).
**Migration**: Remove `TtsProviderMode`, `RemoteTtsConfig`, and remote provider UI controls; safely ignore any legacy remote settings keys stored in `AppSettings` so existing user databases continue loading with offline local synthesis.

### Requirement: OpenAI-compatible URL normalization and cross-platform HTTP transport
**Reason**: Online OpenAI-compatible HTTP TTS endpoints are no longer supported by the application.
**Migration**: Delete `OpenAiRemoteTtsClient` and all remote HTTP TTS transport code; all speech synthesis runs locally via `onas-core`.

### Requirement: Dynamic model and voice discovery from remote endpoint
**Reason**: Online model and voice discovery is outside the offline-only scope of Onas Audio.
**Migration**: Remove remote model/voice discovery and cached remote discovery lists from `TtsController`, `VoicesEngineScreen`, and `AudiobookRepository`.

### Requirement: Chunked raw PCM speech streaming with sample alignment and cancellation
**Reason**: Remote PCM HTTP streaming is replaced entirely by on-device local TTS synthesis.
**Migration**: Remove all remote streaming branches from `SynthesisScheduler`, `ChapterPlaybackCoordinator`, `PlayerController`, and `PreRenderQueueController`.

### Requirement: Unified remote tee-streaming WAV cache and voice preview
**Reason**: Remote tee-recording and remote voice preview are no longer supported.
**Migration**: Remove remote cache namespace (`remote:*`) generation and remote preview logic; existing local WAV caches remain isolated per local engine and voice/scale key.
