---
type: Design System
title: Onas Responsive UI/UX System
description: Visual tokens, adaptive breakpoints, foldable/rotation rules, and core MVP screens for Onas across Desktop, Mobile, Tablet, and Foldables.
tags: [ui, ux, responsive, flutter, foldable, design-system, accessibility]
timestamp: 2026-12-18T12:00:00+07:00
status: stable
---

# Onas Responsive UI/UX System

Design specification for **Onas** (*Sách Nói*) in `apps/onas_app` (Flutter), supporting **Desktop** (Windows/macOS/Linux), **Mobile** (Android/iOS), **Tablet**, **Foldable phones**, and **screen rotation** (portrait & landscape).

## 1. Visual Style & Color Tokens

- **Style**: Minimalism & Swiss Style — calm, low-glare reading surfaces, clear typographic hierarchy, and zero visual clutter.
- **Icons**: Vector icons only (Material Symbols / Lucide); never use emojis as structural UI icons.

| Token | *E.reader Cream* (Light) | *E.reader Dark* (Obsidian) | Usage |
| :--- | :--- | :--- | :--- |
| `Background` | `#F5ECE2` | `#141210` | Outer reading & library canvas |
| `Surface / Dock` | `#FBF4EB` | `#1F1D1A` | Audio docks, control pills, secondary cards |
| `Sheet Surface` | `#4A4A4A` | `#2A2825` | Layered reading & book-list sheets |
| `Foreground (Text)` | `#3D3D3D` | `#F2EDE2` | Primary text (`>= 4.5:1` contrast) |
| `Primary` | `#6B6257` | `#A8A095` | Secondary labels, muted metadata |
| `Secondary` | `#A33D34` | `#F19992` | Chapter headers, active labels |
| `Accent (CTA)` | `#DF5149` | `#DF5149` | Play/Pause CTA, progress bar, accent indicators |
| `Accent Soft` | `#F3D9D3` | `#38211F` | Highlighted sentence, selected pills |
| `Destructive` | `#B91C1C` | `#F87171` | Delete book, engine error states |

The entire application uses the *E.reader* layered presentation exclusively across `ThemeMode.light`, `ThemeMode.dark`, and `ThemeMode.system` (using the 2-hairline `EreaderTopChrome` and vector-only `EreaderOrbPainter` / `HerringboneBadgePainter` geometry). All tokens follow a 3-layer architecture (`OnasPrimitives` → `OnasPalette` → `OnasComponentTokens`). Tapping `MiniPlayerBar` navigates directly to **Đọc & nghe** (`ReaderScreen`), where playback controls live in `EreaderAudioDock` (two-pane/tabletop) or `EreaderInlineAudioBar` + `EreaderCompactAudioFooter` (mobile speed & sleep timer pills).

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
- **Short Landscape (`width >= 560dp && height < 500dp`)**: Full Player switches from vertical stacking to a 2-column horizontal layout (Cover/Active Text left, Controls right) to prevent vertical `RenderFlex` overflow.
- Respect `SafeArea` insets on all edges for notches, Dynamic Island, and gesture bars in landscape.

### E.reader Adaptive Posture Matrix (`OnasAdaptiveSpec`)

`OnasAdaptiveSpec` (`apps/onas_app/lib/layout/onas_adaptive_layout.dart`) resolves five posture booleans from viewport constraints and `MediaQuery.displayFeaturesOf`: `isCompactPortrait`, `isShortLandscape` (`width >= 560 && height < 500`), `isMediumPortrait` (`600–839dp` width with `height >= 500`), `hasVerticalSplit`, and `isTabletop`.

| Posture | Trigger | LibraryScreen | ReaderScreen | Audio Surface |
| :--- | :--- | :--- | :--- | :--- |
| **Compact Portrait (Variant A scroll-away)** | `width < 600`, `height >= 500`, no hinge | Single `CustomScrollView` (`PageStorageKey('ereader_library_book_list')` / `'ereader_library_detail_scroll'`): cream hero scrolls completely off (`0dp` at full collapse), sheet top radius holds `28dp` through the first 75% of the `140dp` collapse then scrubs `28dp → 0dp` over the final 25%, orb parallax `<= 12%` (`120dp × 0.12`), detail primary CTA pinned outside scroll and ordered first in keyboard/switch traversal (`FocusTraversalGroup`). Detail hero omits duplicate `ereaderDetailHeroTitle`. Ghost stepper numerals hidden below `320dp`. | Single `CustomScrollView` (`PageStorageKey('reader_sentence_list')`, one `ScrollController`): cream header scrolls off (`0dp`), frame and pinned toolbar radii hold `28dp` through the first 75% of measured header collapse then scrub `28dp → 0dp` over the final 25%, `<= 12%` badge parallax, opaque sheet-background toolbar pinned via `SliverPersistentHeader(64dp)` clipped to the same 16dp-inset frame and delayed `28dp → 0dp` top radius (herringbone badge layered inside the clipped toolbar surface; prose list uses a 36dp horizontal gutter), cream header shows book title + author while the editorial header shows chapter title only (no duplicate chapter title, no chapter/book unwrapping from top chrome), and EPUB `heading` blocks whose normalized text repeats the chapter title are hidden in both Book Page and Focus modes without disturbing sentence indexes or auto-scroll. Unified `ScrollController` powers mid-chapter auto-scroll without snapping to offset `0`. | Charcoal `EreaderInlineAudioBar` embedded at sheet bottom (`>= 8dp` gaps, `>= 48x48dp` controls, palette-aware track contrast on light sheet) + single-row `EreaderCompactAudioFooter` (`1×` speed pill + `Hẹn giờ` pill, `>= 48x48dp`, `>= 8dp` spacing, tabular elapsed / `-remaining`, `<= 72dp` tall). |
| **Short Landscape** | `width >= 560`, `height < 500` | Side-by-side: cream context pane left (`46%`, clamped `260–380dp`) beside charcoal list/detail sheet; no vertical hero collapse. | Side-by-side: prose sheet left (`~58%`) beside charcoal inline audio bar + quick TOC right; no footer. | Inline `EreaderInlineAudioBar` in right column. |
| **Medium Portrait / Unfolded Square** | `width 600–839`, `height >= 500` | `OnasTwoPane` with independent cream context pane + charcoal list sheet. | `OnasTwoPane(60% start, minEndPaneWidth: 340)` with prose left and TOC + `EreaderAudioDock` right. `EreaderAudioDock` switches to compact padding/gaps below `320dp` inner width so all five `>= 48dp` transport controls fit a `~300dp` end pane without overflow. | Side `EreaderAudioDock` (bottom of end pane). |
| **Foldable / Expanded / Desktop** | Vertical hinge (`postureFlat`), `width >= 840`, or Tabletop horizontal hinge (`postureHalfOpened`) | Hinge-aware or Master-Detail `OnasTwoPane`; top chrome navigation controls stay aligned to the right pane off the hinge gap. | Vertical-hinge/Expanded two-pane (`60%` start) with side `EreaderAudioDock`; Tabletop splits prose above hinge and `EreaderAudioDock` below hinge. | Side `EreaderAudioDock` (or lower tabletop pane). |

- **Reduced motion (`MediaQuery.disableAnimationsOf`)**: Disables Library orb parallax and Reader badge parallax (pinned at base offsets) and snaps programmatic auto-scroll without animated interpolation.
- **Large text & narrow compact (`2.0x` text scale, `300–320dp`)**: Ghost stepper numerals hide and the active index scales down inside its row; the pinned Reader toolbar collapses `"Mục lục"` to an accessible icon button and fits `"Aa ⌄"`, with `>= 8dp` control gaps. `EreaderCompactAudioFooter` keeps a single row at normal text scale and `>= 320dp` width, and reflows its pills above the timer when text scale exceeds `1.2x` or width is below `320dp`. `EreaderInlineAudioBar` accepts `lightSheet` so icons, active track, inactive/buffered track, and thumb use the current palette's readable contrast on a light reading sheet. `EreaderAudioDock` scales down its transport row and timer readout under extreme 2.0x/narrow-pane constraints while preserving `>= 48dp` controls and `>= 8dp` gaps at normal sizes. `EreaderTopChrome` primary row allocates flexible space (`brand` flex 2 left, `EreaderNavTabs` flex 3 right-aligned with `8dp` gaps and ellipsizing labels), and `MiniPlayerBar` hides/scales its tabular time readout when the title slot is narrow so no `RenderFlex` overflows. Paused auto-scroll FAB exposes `liveRegion` semantics, and keyboard/switch focus traversal prioritizes bottom audio controls and primary CTAs.

## 3. Core MVP Screens

1. **Library**: Responsive book grid (`2` cols Compact, `3–4` cols Medium, `4–6` cols Desktop), EPUB import button (`>= 48dp`), search/filter, and per-book progress indicator.
2. **Reader + Synced Audio Player**: Chapter TOC + Hybrid Editorial Reader (`Book Page` continuous paragraph prose via `TextSpan` inline highlighting, plus `Focus` mode for per-sentence follow-along) from `drift` (SQLite), with `Aa` reading appearance sheet (View Mode, Serif/Sans font, `15–24px` size persisted in Drift) and two-phase deterministic auto-scroll across chapter switches. Includes a persistent **Mini-Player** (above `NavigationBar` on Compact, bottom dock on Medium/Expanded) expanding into Full Player. Controls: Play/Pause (`>= 48x48dp`), `-15s / +15s`, speed (`0.8x`–`2.0x`), sleep timer, offline pin.
3. **Engine & Settings (`Engine & Cài đặt`)**: Manage offline models (`vieneu-v3-turbo-q8_0.gguf`, `sea_g2p.bin`, Ngọc Huyền PR #234), CPU thread count, audio playback backend (`SoLoud` / `just_audio`), theme/light preset, live compute backend & `avgRTF` telemetry, synthesis policy, and pre-render queue status.

## 4. Accessibility & Responsive Verification Checklist

- **Touch targets**: Minimum `48x48dp` (`44x44pt` iOS) with `>= 8dp` spacing between adjacent controls.
- **Reduced motion**: Honor `MediaQuery.disableAnimationsOf(context)`.
- **Semantics**: Explicit `Semantics` labels on all icon-only controls; audit with `flutter_a11y_agent`.
- **Automated Viewport Matrix (`WidgetTester`)**:
  - Narrow Compact (`300x700`, ghost numerals hidden)
  - Mobile Portrait (`375x812`) & Landscape (`812x375`)
  - Medium Tablet Portrait (`600x960`, `768x1024`) & Landscape (`1024x768`)
  - Foldable Dual-Pane (`840x900` with simulated center hinge `DisplayFeature`)
  - Desktop (`1280x800`, `1440x900`)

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
