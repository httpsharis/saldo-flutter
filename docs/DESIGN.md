# Design System: Saldo° — Tactile Hardware Ledger

## 1. Visual Theme & Atmosphere
A tactile, Teenage-Engineering-inspired personal finance and double-entry ledger workstation. The atmosphere pairs warm matte architectural stone with high-contrast deep obsidian hardware anchor cards and crisp perforated dot-matrix data visualizations.
- **Density:** Daily App Balanced (`5/10`) with strict breathing room around numbers and zero stacked card clutter.
- **Variance:** Offset Bento & Asymmetric (`7/10`) featuring mixed obsidian/light modular tiles, dimmed decimal numerals, radial tick-ring gauges, and dot-matrix stacked columns.
- **Motion:** Tactile Hardware Spring (`6/10`) — physical button depress (`-1px` / `0.97` scale), crisp spring drawer reveal (`stiffness: 100, damping: 20`), zero blurry glassmorphism.

## 2. Color Palette & Roles
- **Warm Hardware Stone** (`#F3F2EE`) — Primary scaffold canvas and light app backdrop
- **Paper White** (`#FFFFFF`) — Elevated tactile tile surface, keypad keys, and action squircles
- **Matte Control Well** (`#E8E6E0`) — Segmented pill tracks, inactive dot-matrix grid cells, recessed wells
- **Hairline Border** (`#DFDDD6`) — `1px` crisp structural borders on light hardware cards
- **Obsidian Charcoal** (`#141414`) — Hero balance vault cards, active segmented pills, primary ink text, floating bottom navigation dock, pinned bottom category drawer (never pure `#000000`)
- **Obsidian Surface** (`#1E1E20`) — Secondary badges and track wells inside dark obsidian containers
- **Muted Graph** (`#6E6D68`) — Secondary labels, decimal `.00` de-emphasis, subtitles
- **Whisper Stone** (`#9A9892`) — Two-tone muted headline pairs, inactive dock icons, metadata timestamps
- **Signal Emerald** (`#22C55E`) — Primary ledger confirmation CTA, glowing center dock `+` action circle, positive income flow, peak bar column
- **Warm Obligation Gold** (`#C9A24B`) — Dedicated strictly to solo-first casual splits, IOUs, and receivable balance progress
- **Alert Coral** (`#F04438`) — Over-budget warnings, payable debt indicator, sign-out danger action

## 3. Typography Rules
- **Display & UI Sans:** `Geist` or `IBM Plex Sans` — Two-tone tight headlines (e.g., `"Your ledger."` in `#141414` + `"Calm and exact."` in `#9A9892`), `-0.03em` tracking, never `Inter`.
- **Financial & Telemetry Mono:** `IBM Plex Mono` or `JetBrains Mono` — Mandatory for all currency balances, dimmed decimal pairs (`.00`), keypad keys, timestamps, and chart axis callouts with tabular alignment.
- **Editorial Marketing Accent (Web Only):** `Instrument Serif` paired only with asymmetric desktop hero headlines. Strictly banned inside mobile app utility views.

## 4. Component Stylings
- **Obsidian Hero Vault Card:** Generously rounded (`24px`), `#141414` fill, displays `Total balance` + currency/account pill (`PKR · 3 Accts`), large monospace total with dimmed `#6E6D68` decimal digits, inline flow delta pill, and dual-circle geometric mark bottom-right.
- **Floating Obsidian Dock (`999px` pill):** Dark `#141414` floating bottom bar containing the 3 primary tabs (`Ledger`, `Plan`, `AI`) plus a prominent circular Signal Emerald (`#22C55E`) `+` quick-add trigger.
- **Dot-Matrix Visualizations:** Welcome hero emblem and 7-day Spend Velocity chart rendered with crisp `6px–12px` circular LED dots on `#ECEAE3` perforated tracks; peak day highlighted in Signal Emerald (`#22C55E`) with a floating obsidian tooltip capsule (`Rs 4,250`).
- **Radial Tick-Ring Dial:** Circular 36-tick watch gauge with solid `#141414` core hub showing daily allowance burn (`64% used`).
- **Tactile Keypad & Action Keys:** Square/pill `#FFFFFF` hardware tiles with `1px` `#DFDDD6` borders, obsidian `#141414` arithmetic operators, and Signal Emerald full-pill submit CTA.
- **Pinned Obsidian Drawer:** Full-width `#141414` rounded-top (`26px`) drawer anchored at the bottom of analytics screens for category spend progress with thin `4px` glowing tracks.

## 5. Layout Principles
- Strict 3-tab mobile navigation (`Ledger`, `Plan`, `AI`) + modal `+` Quick-Add sheet + `Account` profile sheet.
- Desktop marketing website follows asymmetric split hero (Left editorial typography + Single primary CTA; Right angled dot-grid hardware showcase stage), 2-column zig-zag feature proof bands, and an Obsidian 6-platform download matrix.
- Zero horizontal scroll, minimum `44px` touch targets, single-column mobile collapse below `768px`.

## 6. Anti-Patterns (Banned)
- No `Inter`, `Roboto`, or generic serif fonts (`Times New Roman`, `Georgia`).
- No pure black (`#000000`), no purple/indigo AI gradients, no glassmorphic heavy blur cards.
- No 3 equal horizontal feature cards on marketing sections.
- No fake placeholder names (`John Doe`, `Acme Corp`) or marketing fluff (`Elevate`, `Seamless`, `Unleash`).
- No green background tinting across whole screens — Signal Emerald stays surgical on interactive CTAs and active data signals.
