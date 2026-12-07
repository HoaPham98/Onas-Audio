# Spec Delta: app-branding-and-identity

## Purpose

Establishes consistent `Onas Audio` display branding across all supported platforms and aligns the Windows executable (`OnasAudio.exe`) and installer metadata without breaking existing bundle identifiers or local user data paths.

## ADDED Requirements

### Requirement: Consistent Onas Audio display name across all platforms
The application SHALL present `Onas Audio` as its user-facing display name across Windows, Android, iOS, macOS, Linux, and Web while preserving existing bundle/application identifiers (`com.onas.onas_app`) and Windows AppData storage directories (`com.onas\Onas Audio`).

#### Scenario: Platform shells display Onas Audio
- **WHEN** the application is built or launched on Windows, Android, iOS, macOS, Linux, or Web
- **THEN** the window title, launcher label, bundle display name, and web manifest title read `Onas Audio` instead of `onas_app` or `Onas App`

#### Scenario: Existing user database and asset paths remain intact
- **WHEN** an existing user upgrades to the branded build
- **THEN** application identifiers (`com.onas.onas_app`), `CompanyName` (`com.onas`), and `ProductName` (`Onas Audio`) remain unchanged so local Drift SQLite and downloaded `vieneu` assets are preserved

### Requirement: OnasAudio.exe Windows executable and installer alignment
The Windows runner build, version resource metadata, Inno Setup installer script, and Windows SMTC E2E verification script SHALL produce and target `OnasAudio.exe` as the Windows executable filename.

#### Scenario: Windows release build and installer emit OnasAudio.exe
- **WHEN** the Windows release target or Inno Setup installer builds
- **THEN** the output directory contains `OnasAudio.exe` with matching `InternalName`/`OriginalFilename` metadata, and installer shortcuts and SMTC verification scripts reference `OnasAudio.exe`
