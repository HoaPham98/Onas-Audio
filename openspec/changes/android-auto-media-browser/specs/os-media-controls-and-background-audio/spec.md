# os-media-controls-and-background-audio Specification (Delta)

## ADDED Requirements

### Requirement: Android Auto media browser discovery and library browsing
The Android application SHALL declare Android Auto media capability via `com.google.android.gms.car.application` metadata referencing `@xml/automotive_app_desc` (`<uses name="media" />`) and expose a browsable audiobook hierarchy through `OnasAudioHandler.getChildren(parentMediaId)` and `OnasAudioHandler.playFromMediaId(mediaId)`.

#### Scenario: Discovering Onas Audio on Android Auto
- **WHEN** an Android Auto head unit queries installed media applications
- **THEN** `AndroidManifest.xml` declares `com.google.android.gms.car.application` referencing `res/xml/automotive_app_desc.xml` with `<uses name="media" />` alongside the existing `com.ryanheise.audioservice.AudioService` `MediaBrowserService`

#### Scenario: Browsing audiobooks and chapters from the head unit
- **WHEN** Android Auto calls `getChildren` with `AudioService.browsableRootId` (`"root"`)
- **THEN** the handler returns a list of browsable `MediaItem` entries (`playable: false`) representing the library's audiobooks with `id` `"book:<bookId>"`, title, author, and resolved `content://` `artUri` when a cover image exists
- **AND WHEN** Android Auto calls `getChildren` with `"book:<bookId>"`
- **THEN** the handler returns playable `MediaItem` entries (`playable: true`) for each chapter in that audiobook with `id` `"chapter:<bookId>:<chapterIndex>"`, chapter title, album (book title), artist (author), and duration when known

#### Scenario: Resuming recent playback from Android Auto
- **WHEN** Android Auto calls `getChildren` with `AudioService.recentRootId` (`"recent"`) and an active audiobook exists
- **THEN** the handler returns a single playable `MediaItem` representing the active book/chapter

#### Scenario: Selecting a book or chapter directly on Android Auto
- **WHEN** Android Auto invokes `playFromMediaId` with `"book:<bookId>"` or `"chapter:<bookId>:<chapterIndex>"`
- **THEN** the handler loads the target audiobook (and selects the target chapter when specified) in `PlayerController` and starts playback

#### Scenario: Searching audiobooks from Android Auto
- **WHEN** Android Auto invokes `search(query)` with a non-empty query string
- **THEN** the handler returns matching audiobooks whose title or author contains the query (case-insensitive)
