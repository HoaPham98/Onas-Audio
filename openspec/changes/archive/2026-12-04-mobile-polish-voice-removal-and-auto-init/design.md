# Design

## Context

See `proposal.md` (`Why`). Four targeted fixes span Flutter UI (`player_sheets.dart`, `voices_engine_screen.dart`), startup orchestration (`onas_shell_screen.dart`, `tts_controller.dart`), and Android OEM media notification setup (`MainActivity.kt`, `res/drawable/ic_stat_onas.xml`, `main.dart`).

## Goals / Non-Goals

**Goals:**
- Remove placeholder voice selection UI cleanly without breaking `PlayerController` or Drift `AppSettings` backward compatibility.
- Make Android 13–16 OEM ROMs (Vivo OriginOS) display `AudioService` media notifications reliably by requesting `POST_NOTIFICATIONS` at runtime and providing a monochrome vector notification icon.
- Auto-initialize the offline TTS engine in the background at app launch when assets are already ready on disk.
- Fix circular transport and `-15`/`+15` icon alignment in `FullPlayerView`.

**Non-Goals:**
- Multi-voice model downloads or voice cloning UI.
- Auto-downloading the ~239 MB TTS asset pack on app startup without user consent.
- Modifying `crates/onas-core` or `audio.cpp` C ABI (`>= 0.5.0`).

## Decisions

1. **Keep `selectedVoice` internally while removing UI selectors**
   - *Rationale*: `PlayerController`, `ChapterPlaybackCoordinator`, and `AppSettings` already default to `kOnasVoicePresets.first` (`Ngọc Huyền`). Removing only the UI surfaces (`_ActionDockButton` + `_showVoiceSheet` in `player_sheets.dart`, and `GIỌNG ĐỌC MẶC ĐỊNH` in `voices_engine_screen.dart`) avoids unnecessary Drift schema churn and keeps future multi-voice expansion trivial.

2. **Native `MainActivity.kt` `POST_NOTIFICATIONS` request + `ic_stat_onas.xml`**
   - *Rationale*: Avoiding an extra plugin (`permission_handler`) keeps Android dependencies minimal. Checking `Build.VERSION.SDK_INT >= 33` and calling `ActivityCompat.requestPermissions` in `MainActivity.onCreate` ensures Vivo OriginOS prompts/grants notification permission on first launch. Adding a pure-white alpha vector `res/drawable/ic_stat_onas.xml` and passing `androidNotificationIcon: 'drawable/ic_stat_onas'` in `AudioServiceConfig` satisfies OEM `NotificationCompat` small-icon requirements.

3. **Background `autoInitializeIfReady()` in `TtsController` triggered from `OnasShellScreen.initState`**
   - *Rationale*: Running `unawaited(widget.ttsController.autoInitializeIfReady())` after first frame/mount ensures UI startup stays instant. Inside `TtsController`, `autoInitializeIfReady()` calls `assetManager.checkAssets()`; only if `status.isReady` and `engineStatus.phase == EnginePhase.uninitialized` does it call `bootstrap()`, avoiding any unrequested network download and guarding against duplicate concurrent `initEngine` calls.

4. **Fixed `72x72` Play/Pause `Stack` + `48x48` `IconButton.outlined` + centered `_SkipBadgeIcon`**
   - *Rationale*: Reserving `SizedBox(width: 72, height: 72)` around the center Play/Pause `Stack` prevents layout shift when `CircularProgressIndicator` mounts/unmounts. Using `SizedBox(width: 48, height: 48)` for all 4 outer `IconButton.outlined` buttons in a centered `Row` (with `FittedBox(fit: BoxFit.scaleDown)` fallback on ultra-narrow screens) keeps all 5 circles aligned on one centerline. Removing the opaque `Container(color: surface)` in `_SkipBadgeIcon` and centering `15` inside the `26px` ring prevents square clipping and off-center numerals.

## Risks / Trade-offs

- **[Risk] Concurrent `TtsController.bootstrap()` vs `PlayerController` Play tap during startup** → Both share `FrbSpeechEngineService`; `ChapterPlaybackCoordinator` already awaits/handles engine initialization or retries cleanly if init is in progress.
- **[Risk] Existing widget tests asserting `'Giọng đọc'` in Action Dock or `VoicesEngineScreen`** → Update `test/responsive_shell_test.dart` to assert the 3-button Action Dock and verify `autoInitializeIfReady()` in `test/tts_controller_test.dart` (or `poc_home_screen_test.dart`).
