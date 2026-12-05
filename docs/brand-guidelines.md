# Onas Audio — Brand Guidelines

> **Warm Paper & Low-Glare Slate** — Literary warmth meets local neural voice synthesis.

---

## Quick Reference

| Element | Specification |
|---------|---------------|
| Brand Name | Onas Audio |
| Tagline | Đọc sâu hơn. Nghe ấm hơn. *(Read deeper. Listen warmer.)* |
| Primary Color | #9A4407 |
| Secondary Color | #7C2D12 |
| Accent Color | #F59E0B |
| Dark Canvas | #0F1419 |
| Light Canvas | #F7F2E7 |
| Display / Wordmark Font | Georgia / Editorial Serif |
| UI / Body Font | Inter / System Sans |

---

## 1. Brand Essence & Voice

### Mission
Onas Audio mang trải nghiệm đọc sách EPUB kết hợp nghe sách nói (local neural TTS) mượt mà, riêng tư và không gây mỏi mắt trên cả máy tính lẫn di động.

### Brand Personality
- **Warm & Literary (Ấm áp & Văn chương):** Như trang giấy ngà dưới ánh đèn bàn ấm, tránh sự lạnh lẽo của phần mềm kỹ thuật thuần túy.
- **Calm & Focused (Tĩnh lặng & Tập trung):** Tôn trọng trải nghiệm đọc và nghe dài lâu, giảm thiểu chói lóa và nhiễu thị giác.
- **Crafted & Local-First (Tinh xảo & Riêng tư):** Hoạt động trực tiếp trên thiết bị (Rust + C++ + VieNeu TTS), nhanh, tin cậy và chủ động.

### Voice & Tone
- **Rõ ràng, súc tích, thân thiện** — ưu tiên ngôn từ tự nhiên (tiếng Việt chuẩn mực trong UI: *Thư viện*, *Đọc & Nghe*, *Giọng & Engine*).
- Tránh thuật ngữ kỹ thuật dư thừa ở màn hình đọc/nghe chính; giữ các thông số telemetry gọn gàng với tabular numerals.

---

## 2. Logo System

### Concept: Book & Soundwave (Trang sách & Sóng âm)
Biểu tượng kết hợp **trang sách mở** (nền tảng đọc EPUB) với **5 thanh sóng âm đối xứng** vươn lên từ gáy sách (giọng đọc tổng hợp tự nhiên). Phong cách **Minimalist Warm Editorial** dùng nét bo tròn đồng nhất, đảm bảo sắc nét từ `16×16px` (favicon/taskbar) đến `1024×1024px` (App Store/Desktop).

### Logo Variants

| Variant | File | Use Case |
|---------|------|----------|
| App Icon (Squircle) | `assets/brand/logo-app-icon.svg` / `logo-app-icon-1024.png` | Windows, macOS, Android, Web PWA |
| Icon Mark (Light BG) | `assets/brand/logo-icon.svg` / `logo-icon-512.png` | Tài liệu nền sáng, splash light |
| Icon Mark (Dark BG) | `assets/brand/logo-icon-dark.svg` | Giao diện Dark mode (`#0F1419`) |
| Full Horizontal (Light) | `assets/brand/logo-full-horizontal.svg` | README, website header, docs |
| Full Horizontal (Dark) | `assets/brand/logo-full-horizontal-dark.svg` | Dark header, dark presentation |
| Stacked | `assets/brand/logo-stacked.svg` | Avatar mạng xã hội, thẻ vuông |
| Monochrome Dark | `assets/brand/logo-mono-dark.svg` | In ấn đơn sắc trên nền sáng |
| Monochrome Light | `assets/brand/logo-mono-light.svg` | Watermark / in ấn trên nền tối |

### Clear Space & Minimum Size
- **Khoảng trống an toàn (Clear Space):** Tối thiểu bằng `25%` chiều cao biểu tượng xung quanh tất cả các cạnh.
- **Kích thước tối thiểu:**
  - Icon-only: `16×16px` (favicon/taskbar), `24×24px` (UI).
  - Full Horizontal Logo: chiều rộng tối thiểu `140px`.

### Logo Don'ts
- Không kéo giãn, bóp méo tỷ lệ hoặc xoay nghiêng biểu tượng.
- Không thêm đổ bóng nặng (drop shadow), viền ngoài hay gradient không thuộc bảng màu.
- Không đặt bản màu tối (`logo-icon.svg`) lên nền tối (`#0F1419`) hoặc bản trắng lên nền giấy (`#F7F2E7`).

---

## 3. Color Palette

Các mã màu được đồng bộ trực tiếp từ [`onas_theme.dart`](../apps/onas_app/lib/theme/onas_theme.dart).

### Primary Colors

| Role | Hex | Usage |
|------|-----|-------|
| Primary Copper | #9A4407 | Điểm nhấn chính trên nền sáng (CTA, active indicator, sóng âm logo) |
| Primary Dark | #7C2D12 | Nét trang sách (light logo), tiêu đề phụ, trạng thái nhấn |
| Primary Light | #EFE4CE | Nền nhấn dịu (`accentSoft`) cho chip, badge, highlight |

### Secondary Colors

| Role | Hex | Usage |
|------|-----|-------|
| Secondary Slate | #171F27 | Nền App Icon squircle, surface chế độ tối (`Low-Glare Slate`) |
| Secondary Dark | #0F1419 | Nền chính chế độ tối (`Low-Glare Slate` canvas) |
| Secondary Light | #F7F2E7 | Nền chính chế độ sáng (`Warm Paper Ivory` canvas) |

### Accent Colors

| Role | Hex | Usage |
|------|-----|-------|
| Accent Gold | #F59E0B | Sóng âm trên App Icon & điểm nhấn chính ở Dark mode |
| Accent Dark | #9A3412 | Cảnh báo trên nền sáng |
| Accent Light | #FCD34D | Điểm nhấn phụ trên nền tối (`Low-Glare Slate`) |

### Neutral & Semantic Surfaces

| Token | Light (Warm Paper) | Dark (Low-Glare Slate) |
|-------|--------------------|------------------------|
| Background | `#F7F2E7` | `#0F1419` |
| Surface | `#FDFBF7` | `#171F27` |
| Border | `#E6DEC8` | `#26323E` |
| Foreground | `#1C1917` | `#F1F5F9` |
| Muted / Primary Text | `#6B6257` | `#94A3B8` |
| Success | `#15803D` | `#4ADE80` |
| Info | `#1D4ED8` | `#60A5FA` |
| Destructive | `#DC2626` | `#F87171` |

---

## 4. Typography

| Role | Font Family | Weight | Usage |
|------|-------------|--------|-------|
| Brand Wordmark | Georgia / Editorial Serif | 700 (Bold) | Chữ `Onas` trong logo chính |
| Brand Submark | Inter / Segoe UI | 600 (SemiBold), tracking `+6` | Chữ `AUDIO` dưới/cạnh wordmark |
| Headings (UI) | System Sans / Inter | 600–700 | Tiêu đề màn hình, tên sách |
| Body / Reader | Serif hoặc Sans tùy người đọc | 400 (Regular), line-height `1.5–1.7` | Nội dung chương sách EPUB |
| Telemetry / Timers | `FontFeature.tabularFigures()` | 500 (Medium) | Thời lượng phát, tốc độ `1.0x`, TTFA |

---

## 5. Platform Icon Matrix

| Platform | Target Path | Specification |
|----------|-------------|---------------|
| Windows | `apps/onas_app/windows/runner/resources/app_icon.ico` | Multi-size ICO (`16, 24, 32, 48, 64, 128, 256`) |
| Android | `apps/onas_app/android/app/src/main/res/mipmap-*/ic_launcher.png` | `mdpi (48)` → `xxxhdpi (192)` |
| iOS | `apps/onas_app/ios/Runner/Assets.xcassets/AppIcon.appiconset/` | Opaque full-bleed `20pt` → `1024px` |
| macOS | `apps/onas_app/macos/Runner/Assets.xcassets/AppIcon.appiconset/` | `16px` → `1024px` squircle |
| Web / PWA | `apps/onas_app/web/favicon.png` & `web/icons/Icon-*.png` | `64px`, `192px`, `512px` + maskable |
