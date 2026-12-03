# Design

## Context

`crates/onas-core` (`api.rs`, `engine.rs`, `audio.rs`) currently streams synthesized PCM frames to `cpal` and discards them after playback, with no speed stretching or file replay. `apps/onas_app` (`AudiobookRepository`, `PlayerController`, `ReaderScreen`, `SpeechEngineService`) already persists EPUB chapters and `TtsUtterances` in Drift SQLite (`schemaVersion = 1`), but `PlayerController` only tracks local indices without playing chapter audio. See `proposal.md` for motivation.

## Goals / Non-Goals

**Goals:**
- Implement pure-Rust WSOLA pitch-preserving time-stretching (`0.8x–2.0x`) and mono 16-bit 48 kHz atomic WAV tee-caching/replay/merging inside `crates/onas-core`.
- Expose additive FRB v2 methods (`speak_with_cache`, `play_wav_file`, `set_playback_speed`, `merge_chapter_wav`) and `SpeechEngineService` contract extensions with `mockito` testability.
- Migrate Drift `OnasDatabase` (`schemaVersion = 2`) to add `UtteranceAudioCache` and `ChapterAudioArchives` tables with `500 MB` LRU management (`pinned` support) and book-delete disk cleanup.
- Orchestrate sequential chapter/utterance playback, `PauseSegment` timers, smart Reader auto-scroll (`"Quay lại câu đang phát"`), `±15s` millisecond seek, and real countdown sleep timer (`"Hết chương hiện tại"`).

**Non-Goals:**
- Lossy Opus/M4A encoding (deferred to the follow-up `opus-archive-and-car-audio` change).
- Mobile OS background `audio_service` / `audio_session` CarPlay & Android Auto integration (deferred to `opus-archive-and-car-audio`).
- Any modifications to `audio.cpp` or C ABI `0.5.0`.

## Decisions

1. **Tee-Streaming PCM + Per-Chapter WAV Assembly over per-sentence-only `just_audio` cache**
   - *Choice*: Stream live 80 ms PCM frames straight to `AudioPlayer` (`cpal` via WSOLA) while simultaneously teeing mono 16-bit 48 kHz samples to `<cacheDir>/<bookId>/<chapterId>/<voice>_<packingSig>_u<order>.tmp` -> `.wav`. Once 100% of a chapter's speakable utterances are cached, merge them with `pauseMs` silence into `chapter_<chapterId>_<voice>_<packingSig>.wav` and remove temporary utterance fragments.
   - *Rationale*: Preserves ~141 ms TTFA on first listen, works identically across Windows Desktop and mobile without `just_audio_media_kit` Windows quirks, enables instant `-15s` rewind into already-streamed segments, and eliminates thousands of tiny fragment files.

2. **Pure-Rust WSOLA Time-Stretching (`crates/onas-core/src/wsola.rs`)**
   - *Choice*: Implement Waveform Similarity Overlap-Add (`0.8x–2.0x`, `1.0x` zero-cost passthrough) inside `AudioPlayer` before pushing to the `cpal` ring buffer.
   - *Rationale*: Keeps pitch constant across speeds on both live TTS streaming and cached WAV replay with zero extra C/CMake dependencies in `hook/build.dart`.

3. **Atomic `.tmp` -> `.wav` Cache & Drift `schemaVersion = 2` Migration**
   - *Choice*: Only rename `.tmp` to `.wav` when `speak_with_cache` finishes cleanly without `stop_flag`. Add `UtteranceAudioCache` (`cacheKey PK`, `bookId CASCADE`, `chapterId CASCADE`, `utteranceOrder`, `filePath`, `durationMs`, `sizeBytes`, `lastAccessedAt`) and `ChapterAudioArchives` (`archiveKey PK`, `bookId CASCADE`, `chapterId CASCADE`, `filePath`, `utteranceOffsetsJson`, `durationMs`, `sizeBytes`, `pinned`, `lastAccessedAt`) via Drift `onUpgrade`. Enforce a `500 MB` default LRU quota over unpinned entries and delete `<appSupport>/audio_cache/<bookId>/` on `deleteBook`.
   - *Rationale*: Prevents corrupt partial WAVs if playback stops mid-sentence and bounds disk growth safely (~5.7 MB/min WAV mono 48 kHz) until Opus compression arrives.

4. **Mockable `ChapterPlaybackCoordinator`**
   - *Choice*: Route all coordinator calls through `SpeechEngineService` (`speakWithCache`, `playWavFile`, `setPlaybackSpeed`, `mergeChapterWav`) and `AudioCacheManager` (`NativeDatabase.memory()`), keeping `PlayerController` and Reader sync tests fast without loading native GGUF models.

## Risks / Trade-offs

- **WAV disk footprint (~345 MB/hour)** → Enforced `500 MB` LRU eviction on unpinned entries + explicit per-book directory cleanup + per-chapter merge ready for Step 2 Opus transcoding.
- **Audio seek granularity before full chapter cache** → While live/partially cached, `-15s` seeks accurately within cached/teed WAV offsets and falls back to utterance boundaries + immediate synthesis when jumping far forward into uncached sections.
- **Windows `flutter`/`dart` CLI lockfile hang** → Run all `flutter`, `dart`, and `frb_codegen` commands with `BypassSandbox: true`; keep `cargo test` sandboxed.

## Migration Plan

- Drift `onUpgrade` creates `utterance_audio_cache` and `chapter_audio_archives` when `from < 2` (`m.createTable(...)`), preserving all existing `books`, `chapters`, `paragraphs`, `sentences`, `tts_utterances`, `bookmarks`, and `app_settings` data without loss.
