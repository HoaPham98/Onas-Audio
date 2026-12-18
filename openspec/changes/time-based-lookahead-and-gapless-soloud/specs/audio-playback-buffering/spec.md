# Delta Spec: Audio Playback Buffering & Transitions

## ADDED Requirements

### Requirement: 40s time-based lookahead buffering without chunk-count cap
`ChapterPlaybackCoordinator` SHALL maintain a lookahead prefetch buffer based on remaining buffered audio duration (`40,000ms * speed`), with a minimum of `2` queued utterances and no `maxUtterances` ceiling, whenever speakable utterances remain in the chapter.

#### Scenario: Short utterances at 1.2x speed buffer past 6 chunks until 40s is reached
- **WHEN** playback is active at `1.2x` speed and 6+ short utterances are queued
- **THEN** the prefetch loop continues synthesizing/appending contiguous utterances until `bufferedAheadMs >= 48,000ms` (40s real-time) or the end of the chapter is reached

### Requirement: Cross-chapter 40s time-based prefetch
When the remaining speakable audio in the current chapter is below the `40s` real-time target, `ChapterPlaybackCoordinator` SHALL prefetch leading utterances of the next chapter until the combined ahead buffer (current chapter remainder + next chapter head) reaches `40s` real-time.

#### Scenario: Approaching chapter end prefetches multiple leading utterances of next chapter
- **WHEN** the remaining buffered audio in the current chapter drops below `40s` real-time and a next chapter exists
- **THEN** `ChapterPlaybackCoordinator` synthesizes and caches leading utterances of the next chapter until the combined buffer reaches `40s` real-time

### Requirement: Pre-loaded segment transitions in SoLoudPlayerBackend
`SoLoudPlayerBackend` SHALL pre-load the next queued segment's `AudioSource` while the current segment is playing and start it immediately on `_onVoiceEndedNaturally` before disposing the finished source.

#### Scenario: Advancing to pre-loaded next utterance
- **WHEN** the current utterance finishes playing and `idx + 1` is already in the queue
- **THEN** `SoLoudPlayerBackend` starts playback from the pre-loaded `AudioSource` before disposing the previous source

### Requirement: Persist actual rendered chapter duration across Library, TOC, and Player
When a chapter finishes rendering (via `PreRenderQueueController` or `ChapterPlaybackCoordinator` archive assembly), the app SHALL persist the actual `totalDurationSeconds` to the `chapters` table in Drift DB and refresh `LibraryController` so Library, TOC, and Player show consistent chapter and book durations.

#### Scenario: Rendered chapter updates Library and TOC duration
- **WHEN** a chapter's audio render completes with an actual duration different from the EPUB estimate
- **THEN** `AudiobookRepository.updateChapterDurationSeconds` updates the DB row and `LibraryController` reflects the new chapter and total book duration
