# Proposal: Android Auto MediaBrowser Support

## Why
Onas Audio already exposes Android `MediaBrowserService` and `MediaSession` controls via `audio_service` (fixed in `v0.5.2` with R8 keep rules and `AudioFocus` lifecycle management). However, Android Auto does not list Onas Audio in its media app launcher and cannot browse or select audiobooks/chapters from the car head unit because the automotive descriptor metadata, browse tree (`getChildren`), and direct playback routing (`playFromMediaId`) are not implemented.

## What Changes
- Declare Android Auto media app support in `apps/onas_app/android/app/src/main/AndroidManifest.xml` (`com.google.android.gms.car.application`) pointing to a new `apps/onas_app/android/app/src/main/res/xml/automotive_app_desc.xml` (`<uses name="media" />`).
- Extend `OnasAudioHandler` to accept an optional `LibraryController` (injectable for unit testing) and implement:
  - `getChildren(String parentMediaId)` returning:
    - Under `AudioService.browsableRootId` (`"root"`): browsable audiobook `MediaItem` entries (title, author, cover `artUri` via `FileProvider`).
    - Under a book's media ID (`"book:<bookId>"`): playable chapter `MediaItem` entries (chapter title, book title, author, duration, cover `artUri`).
    - Under `AudioService.recentRootId` (`"recent"`): the currently active book/chapter if present.
  - `playFromMediaId(String mediaId)` to load the selected book and chapter (or resume the selected book at its saved position) and start playback.
  - `search(String query)` (optional/basic): filter audiobooks by title or author for Android Auto voice/text search.
  - Notify `MediaBrowserService` (`customEvent` / `AudioService` queue/children refresh or `notifyChildrenChanged`) when the library list updates (if supported cleanly through `audio_service`).
- Configure `androidBrowsableRootExtras` in `AudioServiceConfig` in `apps/onas_app/lib/main.dart` to hint Android Auto to display books and chapters using standard media list/grid hints (`CONTENT_STYLE_SUPPORTED`, `CONTENT_STYLE_BROWSABLE_HINT`, `CONTENT_STYLE_PLAYABLE_HINT`).
- Add unit tests in `apps/onas_app/test/onas_audio_handler_test.dart` covering `getChildren`, `playFromMediaId`, and `search` without native platform channels.

## Non-Goals
- Android Auto Car App Library (`androidx.car.app`) custom UI templates (not required for standard media apps).
- Android Automotive OS standalone system builds.
- CarPlay support on iOS (separate future change).

## Capabilities
- `os-media-controls-and-background-audio` (modified): add Android Auto `MediaBrowser` discovery, browse tree, and direct `playFromMediaId` playback requirements.
