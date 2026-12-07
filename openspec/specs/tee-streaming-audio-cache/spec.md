# tee-streaming-audio-cache Specification

## Purpose
Streams live synthesized speech immediately while tee-recording mono WAV audio caches in parallel, applies pitch-preserving speed scaling, supports offset seeking, and assembles completed chapters under an LRU disk quota.

## Requirements

### Requirement: Parallel tee-streaming PCM to atomic WAV cache
While streaming 80 ms PCM frames to the native audio device for immediate first-listen playback, the backend SHALL simultaneously record mono 16-bit 48 kHz PCM into a temporary file and atomically rename it to the final `.wav` cache path on utterance completion.

#### Scenario: First-listen streaming caches cleanly without corrupting on stop
- **WHEN** an utterance streams to completion
- **THEN** the `.tmp` file is atomically renamed to the final cache path keyed by chapter, voice, packing signature, and utterance order, whereas stopping mid-utterance discards the partial `.tmp` file

### Requirement: Pitch-preserving playback speed control
The audio playback pipeline SHALL adjust playback speed between `0.8x` and `2.0x` using pitch-preserving speech time-stretching for both live tee-streaming playback and cached WAV replay.

#### Scenario: Changing speed during playback
- **WHEN** the user switches playback speed from `1.0x` to `1.5x`
- **THEN** spoken output speeds up proportionally without shifting vocal pitch upward

### Requirement: Zero-CPU replay and offset seek from cached WAV
When an utterance or chapter archive WAV is already cached, the backend SHALL play directly from disk starting at a requested millisecond offset without invoking TTS inference.

#### Scenario: Rewinding 15 seconds into cached audio
- **WHEN** the user presses `-15s` while playing or after an utterance finishes
- **THEN** playback resumes cleanly from the cached WAV at the target millisecond offset without re-synthesizing text

### Requirement: Per-chapter WAV assembly and LRU cache quota cleanup
Once 100% of a chapter's speakable utterances are cached, the system SHALL assemble them with configured pause gaps into a single per-chapter WAV archive, delete temporary utterance files, and enforce a configurable LRU quota (default `500 MB`) preserving pinned chapters and removing book caches on deletion.

#### Scenario: Assembling full chapter and enforcing LRU quota
- **WHEN** the final missing utterance of a chapter completes caching or total unpinned cache exceeds `500 MB`
- **THEN** the chapter fragments merge into one archive WAV, excess unpinned older entries are evicted by least-recent access while keeping pinned offline chapters intact, and deleting a book removes its cache files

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
