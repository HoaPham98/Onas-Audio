# Tasks

- [x] 1. Create `apps/onas_app/android/app/src/main/res/xml/automotive_app_desc.xml` declaring `<uses name="media" />`.
- [x] 2. Add `<meta-data android:name="com.google.android.gms.car.application" android:resource="@xml/automotive_app_desc" />` to `apps/onas_app/android/app/src/main/AndroidManifest.xml`.
- [x] 3. Extend `OnasAudioHandler` (`apps/onas_app/lib/services/onas_audio_handler.dart`) with optional `LibraryController` injection and implement `getChildren`, `playFromMediaId`, and `search`.
- [x] 4. Pass `libraryController` into `OnasAudioHandler` and configure `androidBrowsableRootExtras` in `AudioServiceConfig` inside `apps/onas_app/lib/main.dart`.
- [x] 5. Add unit tests in `apps/onas_app/test/onas_audio_handler_test.dart` covering `getChildren` (root, book chapters, recent), `playFromMediaId` (book and chapter), and `search`.
- [ ] 6. Run `flutter test test/onas_audio_handler_test.dart test/audio_session_guard_test.dart` and verify Android Auto discovery on a device/DHU with Developer Settings → Unknown sources enabled.
