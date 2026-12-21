<p align="center">
  <img src="assets/brand/logo-full-horizontal.png" alt="Onas Audio Logo" width="440" />
</p>

<p align="center">
  <strong>Đọc sâu hơn. Nghe ấm hơn.</strong><br/>
  Ứng dụng đọc sách EPUB &amp; nghe sách nói tiếng Việt chạy hoàn toàn trên thiết bị (Local Neural TTS).
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Flutter-3.x-02569B?logo=flutter&logoColor=white" alt="Flutter" />
  <img src="https://img.shields.io/badge/Rust-onas--core-000000?logo=rust&logoColor=white" alt="Rust" />
  <img src="https://img.shields.io/badge/Engine-VieNeu%20TTS-9A4407" alt="VieNeu TTS" />
  <img src="https://img.shields.io/badge/Platform-Windows%20%7C%20Android%20%7C%20iOS%20%7C%20macOS%20%7C%20Web-171F27" alt="Platforms" />
</p>

---

## Giới thiệu

**Onas Audio** kết hợp trình đọc sách điện tử EPUB với bộ tổng hợp giọng nói tiếng Việt ngoại tuyến (**VieNeu TTS** qua `crates/onas-core` và `audiocpp`), cho phép bạn chuyển đổi mượt mà giữa **đọc mắt** và **nghe sách nói** mà không phụ thuộc đám mây.

### Tính năng nổi bật

- **Thư viện EPUB thông minh:** Nhập sách EPUB, tự động tách chương, chuẩn hóa văn bản tiếng Việt (`vietnamese_nfc`) và đóng gói câu đọc tự nhiên (`utterance_packer`).
- **Đọc & Nghe đồng bộ:** Chuyển tiếp liền mạch giữa đọc văn bản và phát âm thanh, hỗ trợ bộ nhớ đệm audio (`AudioCacheManager`) và render trước các chương tiếp theo (`PrerenderQueueController`).
- **Giọng & Engine Local-First:** Quản lý giọng đọc, theo dõi hiệu năng tổng hợp (TTFA, tốc độ tổng hợp) trực tiếp trên thiết bị.
- **Giao diện Warm Paper & Low-Glare Slate:**
  - *Warm Paper (Ivory / Paperwhite Stone):* Bảng màu giấy ngà ấm áp (`#F7F2E7`), giảm chói khi đọc lâu.
  - *Low-Glare Slate:* Nền tối dịu mắt (`#0F1419`) với điểm nhấn vàng hổ phách (`#F59E0B`) cho ban đêm.
- **Điều khiển Media đa nền tảng:** Hỗ trợ phím media hệ thống (`audio_service`, `desktop_media_controls_bridge`) trên Windows, Linux, Android và iOS.

---

## Kiến trúc dự án

```text
onas-audio/
├── apps/onas_app/          # Ứng dụng Flutter đa nền tảng (UI, Reader, Player, Drift DB)
├── crates/onas-core/       # Core Rust FFI (flutter_rust_bridge) điều phối TTS & audio
├── assets/
│   ├── brand/              # Bộ nhận diện thương hiệu (SVG & PNG logo/icon)
│   ├── vieneu/             # Tài nguyên model giọng đọc VieNeu TTS
│   ├── design-tokens.json  # Design tokens chuẩn hóa
│   └── design-tokens.css   # CSS custom properties (Light & Dark)
├── docs/
│   └── brand-guidelines.md # Tài liệu hướng dẫn thương hiệu & màu sắc
└── scripts/                # Công cụ hỗ trợ build & phát triển
```

---

## Khởi chạy nhanh

### Yêu cầu môi trường
- **Flutter SDK** (`^3.13.5` Dart SDK)
- **Rust toolchain** (nếu build lại `crates/onas-core`)

### Chạy ứng dụng

```bash
cd apps/onas_app
flutter pub get
flutter run -d windows
```

---

## Cài đặt & cập nhật

Tải bản phát hành mới nhất tại [GitHub Releases](https://github.com/HoaPham98/Onas-Audio/releases/latest).

| Nền tảng | Tệp phát hành |
| --- | --- |
| Windows (x64) | `Onas-Audio-v<version>-windows-x64-setup.exe` hoặc `Onas-Audio-v<version>-windows-x64-portable.zip` |
| Linux (x64) | `Onas-Audio-v<version>-linux-x64.tar.gz` |
| macOS (arm64) | `Onas-Audio-v<version>-macos-arm64.zip` |
| Android (arm64) | `Onas-Audio-v<version>-android-arm64.apk` |
| iOS (arm64, không ký) | `Onas-Audio-v<version>-ios-arm64-unsigned.ipa` |

### iOS (SideStore / AltStore)

Yêu cầu iOS 15.0 trở lên. Thêm nguồn (source) một lần duy nhất:

- URL nguồn: `https://github.com/HoaPham98/Onas-Audio/releases/latest/download/apps.json`
- Mở nhanh trong SideStore: `sidestore://source?url=https://github.com/HoaPham98/Onas-Audio/releases/latest/download/apps.json`

Sau khi thêm nguồn, cài **Onas Audio** từ trang ứng dụng của nguồn. Khi có bản phát hành mới, SideStore/AltStore tự phát hiện phiên bản mới và hiển thị nút **Update** trong **My Apps**. Tệp IPA là bản không ký; SideStore/AltStore sẽ ký lại bằng Apple ID của bạn. Để nhận cập nhật qua nguồn, ứng dụng cần được cài từ chính nguồn này.

### iOS (LiveContainer)

LiveContainer không đọc nguồn `apps.json` cho ứng dụng khách. Hãy tải trực tiếp tệp `Onas-Audio-v<version>-ios-arm64-unsigned.ipa` từ [GitHub Releases](https://github.com/HoaPham98/Onas-Audio/releases/latest), sau đó:

1. Mở LiveContainer và nhấn dấu **+** để chọn tệp IPA.
2. Khi có bản phát hành mới, tải IPA mới và nhập lại vào LiveContainer để cập nhật.

---

## Thương hiệu & Design System

Bộ nhận diện của Onas Audio lấy cảm hứng từ **trang sách mở kết hợp sóng âm thanh** (*Minimalist Warm Editorial*):

- Tài liệu hướng dẫn đầy đủ: [`docs/brand-guidelines.md`](docs/brand-guidelines.md)
- Tài nguyên vector & icon: [`assets/brand/`](assets/brand/)
- Design tokens: [`assets/design-tokens.json`](assets/design-tokens.json) · [`assets/design-tokens.css`](assets/design-tokens.css)
