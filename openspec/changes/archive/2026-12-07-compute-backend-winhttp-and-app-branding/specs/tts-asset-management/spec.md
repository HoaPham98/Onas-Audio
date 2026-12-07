# Spec Delta: tts-asset-management

## MODIFIED Requirements

### Requirement: Resumable verified TTS asset download
The application SHALL download missing or invalid VieNeu-TTS v3 Turbo assets (`vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, `voices/ngoc_huyen/ref_codes.txt`, `voices/ngoc_huyen/speaker.emb.txt`) using the native Windows WinHTTP stack on Windows (Schannel TLS, Windows Certificate Store, system proxy) and standard HTTP elsewhere, with `User-Agent`, bounded retry + HTTP `Range` resume, SHA-256 verification, lock-resilient atomic rename, and throttled progress notifications.

#### Scenario: Downloading missing assets on Windows via native Schannel TLS
- **WHEN** the user downloads `sea_g2p.bin` or other assets on Windows (including behind corporate/AV TLS proxies or GitHub Release redirects)
- **THEN** the default HTTP client delegates TLS and proxy resolution to Windows WinHTTP so trusted Windows Certificate Store chains succeed without BoringSSL `CERTIFICATE_VERIFY_FAILED` errors

#### Scenario: Downloading missing assets with progress and checksum verification
- **WHEN** the user starts downloading the VieNeu-TTS v3 Turbo asset pack
- **THEN** each missing file downloads into a `.part` temporary file while reporting throttled aggregate bytes downloaded and total bytes, verifies its SHA-256 digest (when configured) and non-empty integrity, retries transient Windows file-lock errors during rename, and atomically moves to its target path before `checkAssets` marks the pack ready

#### Scenario: Resuming or cancelling an interrupted download
- **WHEN** a download is interrupted by transient network loss or cancelled by the user
- **THEN** transient network failures perform bounded retries with HTTP `Range` resumption against `.part` bytes, user cancellation stops cleanly preserving `.part` bytes, and target asset files remain uncorrupted
