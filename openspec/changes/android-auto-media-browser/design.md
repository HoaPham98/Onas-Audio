# Design: Android Auto MediaBrowser Support

## Context
- `OnasAudioHandler` (`apps/onas_app/lib/services/onas_audio_handler.dart`) already extends `BaseAudioHandler with SeekHandler`, publishes `mediaItem` and `playbackState`, and resolves local cover paths to Android `content://com.onas.onas_app.fileprovider/onas_covers/...` URIs.
- `LibraryController` (`apps/onas_app/lib/controllers/library_controller.dart`) holds `allBooks` (`List<Audiobook>`) in memory backed by Drift `watchBooks()`.
- `PlayerController` (`apps/onas_app/lib/controllers/player_controller.dart`) supports `loadBook(book, autoPlay: true, restoreProgress: ...)` and `selectChapter(index)`.
- `audio_service` `0.18.19` already handles `MediaBrowserServiceCompat.onGetRoot()`, `onLoadChildren()`, `onSearch()`, and `onPlayFromMediaId()` on Android and delegates them to `AudioHandler.getChildren()`, `search()`, and `playFromMediaId()`.

## Approach

### 1. Android Manifest & Automotive Descriptor
- Add `apps/onas_app/android/app/src/main/res/xml/automotive_app_desc.xml`:
  ```xml
  <?xml version="1.0" encoding="utf-8"?>
  <automotiveApp>
      <uses name="media" />
  </automotiveApp>
  ```
- Add inside `<application>` in `apps/onas_app/android/app/src/main/AndroidManifest.xml`:
  ```xml
  <meta-data
      android:name="com.google.android.gms.car.application"
      android:resource="@xml/automotive_app_desc" />
  ```

### 2. Media ID Convention
Keep media IDs deterministic, URL-safe, and easy to parse without extra DB lookups:
- Root: `AudioService.browsableRootId` (`"root"`)
- Recent: `AudioService.recentRootId` (`"recent"`)
- Book folder: `"book:<book.id>"` (browsable, `playable: false`)
- Chapter item: `"chapter:<book.id>:<chapterIndex>"` (playable, `playable: true`)

### 3. `OnasAudioHandler` Extensions
Add an optional `LibraryController? libraryController` parameter to `OnasAudioHandler` (passed from `main.dart`).
- `getChildren(String parentMediaId, [Map<String, dynamic>? options])`:
  - If `parentMediaId == AudioService.recentRootId`: return `[activeItem]` if `activeBook != null && activeChapter != null`, else `[]`.
  - If `parentMediaId == AudioService.browsableRootId`: map `libraryController?.allBooks ?? (activeBook != null ? [activeBook] : [])` to browsable `MediaItem` entries.
  - If `parentMediaId.startsWith('book:')`: find book by ID, map `book.chapters` to playable `MediaItem` entries with `id: 'chapter:${book.id}:$index'`, `title: chapter.title`, `album: book.title`, `artist: book.author`, `artUri: resolveArtworkUri(book.coverImagePath)`.
  - Otherwise return `[]`.
- `playFromMediaId(String mediaId, [Map<String, dynamic>? extras])`:
  - If `mediaId.startsWith('chapter:')`: parse `<bookId>` and `<chapterIndex>`, find the book, call `loadBook(book, autoPlay: true, restoreProgress: false)` then `selectChapter(chapterIndex)` (if valid).
  - If `mediaId.startsWith('book:')`: parse `<bookId>`, find the book, call `loadBook(book, autoPlay: true, restoreProgress: true)`.
- `search(String query, [Map<String, dynamic>? extras])`:
  - Case-insensitive substring match against `book.title` and `book.author`, returning browsable `MediaItem` entries.

### 4. `AudioServiceConfig` Hints
In `apps/onas_app/lib/main.dart`, pass `libraryController: libraryController` to `OnasAudioHandler(...)` and add `androidBrowsableRootExtras` to `AudioServiceConfig`:
```dart
androidBrowsableRootExtras: const {
  'android.media.browse.CONTENT_STYLE_SUPPORTED': true,
  'android.media.browse.CONTENT_STYLE_BROWSABLE_HINT': 2, // Grid for books
  'android.media.browse.CONTENT_STYLE_PLAYABLE_HINT': 1,  // List for chapters
},
```
