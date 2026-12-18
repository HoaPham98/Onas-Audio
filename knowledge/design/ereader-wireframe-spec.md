---
title: E.reader Design Reference & Wireframe Spec
description: Extracted visual spec, 6-screen layout structure, palette, typography, and component rules from the original E.reader design & wireframe images.
tags: [design, wireframe, ereader, okf, ui-ux]
timestamp: 2026-12-18T14:38:00+07:00
status: stable
---

# E.reader Design Reference & Wireframe Spec

Extracted from the original E.reader reference images:
- [ereader-result-screens.jpg](assets/ereader-result-screens.jpg) — 6 rendered screens (`Result`)
- [ereader-wireframe-tokens.jpg](assets/ereader-wireframe-tokens.jpg) — Low-fidelity wireframe, color tokens, and typography

## 1. Visual Tokens
- **Cream Background**: `#f4e9dc`
- **Charcoal Sheet**: `#494949`
- **Coral Accent**: `#e85a56`
- **Fonts**: `Gibson` & `Avenir` (mapped to `OnasFontResolver` in Flutter)
- **Motifs**:
  - Coral orb + thin coral ring + white inner arc (used in cream hero/context panes)
  - Circular herringbone pattern badge (layered inside sheet/card corners)
  - 2-hairline top chrome (`E.reader` / `Onas.reader` + nav tabs on row 1, contextual back/status on row 2)

## 2. Screen Structure (6 Reference Screens)
1. **Onboarding / Cover**: Cream canvas, decorative coral/herringbone circles, editorial title, bottom-right `→` CTA.
2. **Library List**: Cream top hero (`Select The History Of Your Choice`) + coral orb; full-width rounded charcoal sheet (`28dp` top radius) containing list items separated by hairlines with `→` action.
3. **Book Detail**: Cream top hero with large tabular index (`Read nr. 23`), ghost indices (`24`, `25`), `← →` stepper, coral orb; rounded charcoal sheet below with book title, description, and `→ Keep Reading`.
4. **Reader (Pure Reading)**: 2-hairline top chrome; compact cream header (book title + bookmark icon); inset rounded charcoal reading card (`mx-3` / `16dp` inset, `28dp` top radius) with top toolbar (`audio`, `contrast`, `Aa⌄`), `Chapter 1` heading, prose body, and page indicator (`1/37`).
5. **Reader (With Audio Player)**: Same inset charcoal card, plus an inline dark audio scrubber bar (`⏮`, coral `⏸`, `⏭`) docked at the bottom of the card, and an outer cream footer (`07:13:00` / `-06:48:00` + narrator/text credit).
6. **Profile / History**: Cream user header + rounded charcoal stats card (`07`, `12`, `23`).

## 3. Key Rules for AI Implementation
- **No Floating Action Button (FAB) over prose**: Neither the wireframe nor the 6 rendered screens contain any floating pill/FAB overlapping the reading text. Aux actions (like "Quay lại câu đang phát") should live in the toolbar or non-overlapping chrome, not on top of prose.
- **No duplicate titles**: Book title belongs in one primary place per screen (not repeated across hero and sheet).
- **Inset Reader Card vs Full-Width Library Sheet**: Library list/detail sheets span full width on compact mobile; Reader prose card is inset horizontally (`16dp`) with rounded top corners (`28dp`).
