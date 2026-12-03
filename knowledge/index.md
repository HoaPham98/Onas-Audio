---
okf_version: "1.0"
---

# Onas Audio — Open Knowledge Base

Curated technical knowledge for **Onas** (*Sách Nói* — offline, on-device Vietnamese/English audiobook application) built as a monorepo with **Flutter**, **`flutter_rust_bridge` v2 (Native Assets)**, **`onas-core` (Rust)**, and **`audio.cpp` (`vieneu_v3_turbo`)**.

## Structure

- [Decision & Provenance Log](log.md) — Chronological record of PoC benchmarks, architectural choices, and upstream references.

### Architecture
- [Monorepo Architecture: Flutter + FRB v2 + onas-core](architecture/monorepo-flutter-rust.md) — Monorepo layout, Rust core boundaries, EPUB/library ownership, and mobile background audio strategy.

### Design & UX
- [Onas Responsive UI/UX System](design/ui-responsive-system.md) — Warm Paper / Low-Glare Slate color tokens, adaptive breakpoints, foldable hinge & rotation rules, and core MVP screens.

### Engine & Speech Synthesis
- [VieNeu-TTS v3 Turbo & audio.cpp C ABI Integration](engine/vieneu-v3-turbo-capi.md) — `audiocpp_stream_set_event_callback` (ABI `0.5.0`), `sea-g2p-rs`, Q8_0 GGUF model, Ngọc Huyền (PR #234) voice assets, and verified Windows benchmarks.

### DevOps & Build
- [CI/CD & Flutter Native Assets Pipeline](devops/cicd-native-assets.md) — Two-tier prebuilt `libaudiocpp` artifact pipeline + `hook/build.dart` packaging for Windows, Android, iOS, and macOS.
