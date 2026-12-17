---
type: Design System
title: Onas Responsive UI/UX System
description: Visual tokens, adaptive breakpoints, foldable/rotation rules, and core MVP screens for Onas across Desktop, Mobile, Tablet, and Foldables.
tags: [ui, ux, responsive, flutter, foldable, design-system, accessibility]
timestamp: 2026-12-03T11:12:00+07:00
status: stable
---

# Onas Responsive UI/UX System

Design specification for **Onas** (*Sách Nói*) in `apps/onas_app` (Flutter), supporting **Desktop** (Windows/macOS/Linux), **Mobile** (Android/iOS), **Tablet**, **Foldable phones**, and **screen rotation** (portrait & landscape).

## 1. Visual Style & Color Tokens

- **Style**: Minimalism & Swiss Style — calm, low-glare reading surfaces, clear typographic hierarchy, and zero visual clutter.
- **Icons**: Vector icons only (Material Symbols / Lucide); never use emojis as structural UI icons.

| Token | Light Default (*Warm Paper Ivory*) | Paperwhite Stone | Dark Mode (*Low-Glare Slate*) | Usage |
| :--- | :--- | :--- | :--- | :--- |
| `Background` | `#F7F2E7` | `#FAF7F2` | `#0F1419` | Primary reading & library canvas |
| `Surface / Card` | `#FDFBF7` | `#F2ECE1` | `#171F27` | Book cards, Mini-Player, control panels |
| `Border` | `#E6DEC8` | `#E2D9C8` | `#26323E` | Subtle hairline dividers |
| `Foreground (Text)` | `#1C1917` | `#1F1B16` | `#F1F5F9` | Primary text (`>= 4.5:1` contrast) |
| `Primary` | `#6B6257` | `#635B50` | `#94A3B8` | Secondary labels, inactive nav icons |
| `Secondary` | `#7C2D12` | `#7C2D12` | `#FCD34D` | Chapter headers, reading status accents |
| `Accent (CTA)` | `#9A4407` | `#9A4407` | `#F59E0B` | Play/Pause CTA, progress bar, active sentence highlight |
| `Accent Soft` | `#EFE4CE` | `#E8DEC8` | `#2B2111` | Highlighted sentence, selected nav indicator |
| `Destructive` | `#DC2626` | `#DC2626` | `#F87171` | Delete book, engine error states |

Select Light presets in Settings (`OnasLightPreset`): **Warm Paper (Ivory)** (`ivoryOnSand`, default), **Paperwhite Stone** (`tonalStone`), and **E.reader Cream** (`ereaderCream`: `#F5ECE2` cream canvas, `#4A4A4A` charcoal sheets, `#DF5149` coral accent, `#F5F2EE` / `#D6D3CF` sheet ink, 2-hairline top chrome, and vector-only `EreaderOrbPainter` / `HerringboneBadgePainter` geometry). All tokens follow a 3-layer architecture (`OnasPrimitives` → `OnasPalette` → `OnasComponentTokens`).

### Typography
- **Three User-Selectable Presets (`ReaderFontFamily` via `package:google_fonts` with system fallbacks)**:
  1. **Be Vietnam Pro** (`beVietnamPro`, default): `Be Vietnam Pro` across UI, display numerals, and reading prose.
  2. **Outfit + DM Sans** (`outfitDmSans`): `Outfit` for display numerals/headings paired with `DM Sans` for UI and body prose.
  3. **Newsreader** (`newsreader`): `Be Vietnam Pro` for UI/display numerals paired with `Newsreader` serif for long-form reading prose.
- **Timers & Telemetry** (`04:12 / 18:30`, `1.25x`, `TTFA`, `RTF`): Tabular numerals (`fontFeatures: [FontFeature.tabularFigures()]`) to prevent horizontal jitter during live playback.

## 2. Adaptive Layout & Breakpoints

All screens wrap outer chrome in `SafeArea` and compute layout from `LayoutBuilder` (`constraints.maxWidth` / `constraints.maxHeight`) rather than fixed pixel widths.

```text
+--------------------+------------------------+-----------------------------------+
| Compact (< 600dp)  | Medium (600 - 839dp)   | Expanded (>= 840dp / Desktop)     |
| Phone Portrait     | Phone Landscape /      | Tablet Landscape / Desktop        |
|                    | Small Tablet / Unfold  | (>= 1024dp)                       |
+--------------------+------------------------+-----------------------------------+
| [ Top App Bar ]    | [Rail] [ Main Pane   ] | [Rail] [ Left Pane ] [ Right    ] |
|                    | [    ] [             ] | [    ] [ Library / ] [ Reader / ] |
| [ Single Pane ]    | [    ] [ 2-col Grid  ] | [    ] [ Chapter   ] [ Synced   ] |
| [ Content     ]    | [    ] [             ] | [    ] [ TOC       ] [ Text     ] |
|                    |                        |                                   |
| [ Mini-Player ]    | [    ] [ Mini-Player ] | [         Player Dock           ] |
| [ Bottom Nav  ]    |                        |                                   |
+--------------------+------------------------+-----------------------------------+
```

### Foldable Phones (`MediaQuery.displayFeaturesOf(context)`)
- Inspect `DisplayFeature` entries (`DisplayFeatureType.hinge` / `DisplayFeatureType.fold`) and never render interactive controls or text across `feature.bounds`.
- **Flat Posture (`postureFlat`) + Vertical Hinge**: Split into a hinge-aligned two-pane layout (Left: Library / Chapter TOC, Right: Reader / Player).
- **Half-Opened (`postureHalfOpened`) + Horizontal Hinge (Tabletop Mode)**: Top pane shows Book Cover + active synced sentence; bottom pane shows Playback controls + scrub bar.

### Screen Rotation (Portrait & Landscape)
- Never lock screen orientation; preserve scroll and reading offsets using `PageStorageKey` and Drift/controller state.
- **Short Landscape (`width >= 600dp && height < 500dp`)**: Full Player switches from vertical stacking to a 2-column horizontal layout (Cover/Active Text left, Controls right) to prevent vertical `RenderFlex` overflow.
- Respect `SafeArea` insets on all edges for notches, Dynamic Island, and gesture bars in landscape.

## 3. Core MVP Screens

1. **Library**: Responsive book grid (`2` cols Compact, `3–4` cols Medium, `4–6` cols Desktop), EPUB import button (`>= 48dp`), search/filter, and per-book progress indicator.
2. **Reader + Synced Audio Player**: Chapter TOC + Hybrid Editorial Reader (`Book Page` continuous paragraph prose via `TextSpan` inline highlighting, plus `Focus` mode for per-sentence follow-along) from `drift` (SQLite), with `Aa` reading appearance sheet (View Mode, Serif/Sans font, `15–24px` size persisted in Drift) and two-phase deterministic auto-scroll across chapter switches. Includes a persistent **Mini-Player** (above `NavigationBar` on Compact, bottom dock on Medium/Expanded) expanding into Full Player. Controls: Play/Pause (`>= 48x48dp`), `-15s / +15s`, speed (`0.8x`–`2.0x`), sleep timer, offline pin.
3. **Engine & Settings (`Engine & Cài đặt`)**: Manage offline models (`vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, Ngọc Huyền PR #234), CPU thread count, audio playback backend (`SoLoud` / `just_audio`), theme/light preset, live compute backend & `avgRTF` telemetry, synthesis policy, and pre-render queue status.

## 4. Accessibility & Responsive Verification Checklist

- **Touch targets**: Minimum `48x48dp` (`44x44pt` iOS) with `>= 8dp` spacing between adjacent controls.
- **Reduced motion**: Honor `MediaQuery.disableAnimationsOf(context)`.
- **Semantics**: Explicit `Semantics` labels on all icon-only controls; audit with `flutter_a11y_agent`.
- **Automated Viewport Matrix (`WidgetTester`)**:
  - Mobile Portrait (`375x812`) & Landscape (`812x375`)
  - Tablet Portrait (`768x1024`) & Landscape (`1024x768`)
  - Foldable Dual-Pane (`840x900` with simulated center hinge `DisplayFeature`)
  - Desktop (`1440x900`)

## 5. Adaptive Telemetry & Offline Pre-Render UX

- **Engine Telemetry Card (`_EngineTelemetryCard` in `VoicesEngineScreen`)**:
  - Header `HIỆU NĂNG XỬ LÝ (AI TTS)` with `Đặt lại số đo` (`>= 48dp` height).
  - Compute backend badge combining vector icon + text (`Vulkan (GPU)` / `Metal (GPU)` with `Icons.bolt_rounded` and `palette.accentSoft`, or `CPU (Fallback)` with `Icons.developer_board_rounded` and `outline` border).
  - Three responsive `OnasTheme.tabular` metric tiles (`RTF TRUNG BÌNH`, `PHẢN HỒI (TTFA)`, `ĐÃ ĐO`) that reflow cleanly via `Wrap` / `LayoutBuilder` on `375dp` and `2.0x` text scale. `avgRTF` classification: `< 0.85x` (`Mượt (Stream)`), `0.85x–1.29x` (`Đệm sâu (4 câu)`), `>= 1.30x` (`Chậm (Nên tạo trước)` using `palette.errorText`).
  - `CHẾ ĐỘ PHÁT SÁCH NÓI` 3-segment control (`Tự động`, `Stream`, `Tạo trước`) persisted in Drift `AppSettings`.
- **Pre-Render Playback Feedback (`FullPlayerView` & `ReaderScreen`)**:
  - While pre-rendering the active chapter before playback starts, `FullPlayerView` surfaces sentence-level progress (`"Đang tạo âm thanh: X/Y câu (Z%)..."`) and a `3dp` `LinearProgressIndicator` (`palette.accent`), while keeping Play/Pause interactive to cancel/pause.
  - When `avgRTF >= 1.30` triggers Auto Pre-render, show a non-blocking banner with a `"Đổi sang phát thử"` override action.
- **Multi-Chapter Pre-Render Queue (`ReaderScreen` TOC + `VoicesEngineScreen`)**:
  - Top of Chapter TOC provides `"Chuẩn bị nghe offline"` (`>= 48dp`) opening a quick-scope sheet (`3 chương tiếp theo`, `10 chương tiếp theo`, `Tất cả chương còn lại`).
  - Completed chapters display `Icons.offline_pin_rounded` (`palette.accent`) in the TOC.
  - Active/paused queue renders `_PreRenderQueueCard` with `Semantics(liveRegion: true)` progress, `Tạm dừng` / `Tiếp tục`, and `Hủy` (`>= 48dp` height, `>= 8dp` spacing), saving & pinning each finished chapter immediately.
