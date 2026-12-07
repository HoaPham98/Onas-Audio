# Spec Delta: tee-streaming-audio-cache

## ADDED Requirements

### Requirement: Active-chapter utterance fragment retention during archive assembly
When assembling a merged chapter archive for a chapter currently being played from per-utterance files, the cache manager SHALL persist and pin the merged archive immediately while deferring deletion of that chapter's per-utterance WAV files and cache rows until active playback releases the chapter.

#### Scenario: Background pre-render finishes assembling the chapter currently playing sequentially
- **WHEN** background pre-rendering completes the final utterance of a chapter currently playing from sequential per-utterance WAV files and assembles its merged archive
- **THEN** the merged chapter archive is saved to disk and marked pinned, active playback finishes the remaining queued per-utterance files without missing-file errors, and deferred cleanup removes the redundant per-utterance files once playback switches chapters or stops

### Requirement: In-progress pre-render fragment pinning against LRU eviction
Utterance fragments synthesized by background offline pre-rendering SHALL be recorded as pinned immediately upon completion so the `500 MB` LRU cache eviction budget never removes earlier fragments of a partially rendered chapter before full-chapter assembly completes.

#### Scenario: Tight LRU budget during multi-utterance background pre-rendering
- **WHEN** background pre-rendering records utterances `0..13` of a chapter while total cached bytes exceed the LRU quota threshold
- **THEN** older unpinned cache entries may be evicted first while pinned fragments `0..13` remain on disk until the merged `chapter.wav` archive is assembled and inherits pinned status
