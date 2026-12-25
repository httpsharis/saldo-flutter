# Saldo° Marketing Site Implementation & App Handoff Context

**Scope:** Public flagship marketing & download site (`apps/site/`)  
**Status:** Implemented & verified (`astro check`, `astro build`, headless Chromium at 1440×900 & 375×812)  
**Design Spec:** `docs/DESIGN.md` ("Saldo° — Tactile Hardware Ledger")

---

## 1. Implemented Files & Component Architecture (`apps/site/`)

```text
apps/site/
├── package.json                    # Astro ^5.7.10, Tailwind ^3.4.19, three, gsap, geist, @fontsource/*, @astrojs/check, typescript ^5.8.0
├── tailwind.config.mjs             # Canonical DESIGN.md palette & typography tokens
├── astro.config.mjs                # Static output + Tailwind integration
├── public/
│   └── favicon.svg                 # Saldo° Obsidian + Emerald/Gold dual-circle mark
└── src/
    ├── styles/
    │   └── global.css              # CSS custom properties, paper dot grain, marquee, ledPulse, tabular-nums, reduced-motion
    ├── data/
    │   └── releases.ts             # Typed 6-platform release/CI target metadata + SHA-256 & MIT verification payloads
    ├── layouts/
    │   └── BaseLayout.astro        # HTML5 shell, bundled Geist / Instrument Serif / JetBrains Mono font imports, metadata
    ├── components/
    │   ├── FloatingNav.astro       # Section 1: Corner telemetry + Detached Obsidian pill nav + emerald Get APK ↗ + mobile menu
    │   ├── HeroDotWave.astro       # Interactive Three.js + GSAP perforated dot-wave background (with 2D Canvas fallback)
    │   ├── HeroSection.astro       # Section 2: Editorial hero + live Obsidian balance pill + 3D Z-axis stack (Vault, 36-Tick Sync Dial, 7-Day Velocity)
    │   ├── KineticMarquee.astro    # Section 3: Full-bleed continuous ticker band
    │   ├── WorkbenchSection.astro  # Section 4: 7+5 Double-Bezel Workbench (Live Journal Diff + Working Math Keypad, Horizontal 16-LED Obligations, Optical Receipt Engine)
    │   └── DownloadChamber.astro   # Section 5: Deep Obsidian #141414 2x3 platform matrix + Release Status Modal + SALDO° footer
    └── pages/
        └── index.astro             # Page composition for all 5 sections
```

---

## 2. Design Tokens & Visual Conventions Applied (`docs/DESIGN.md`)

### Color Palette
| Token (`tailwind.config.mjs`) | CSS Variable | Hex | Usage |
|---|---|---|---|
| `stone` | `--saldo-stone` | `#F3F2EE` | Primary warm architectural stone canvas |
| `paper` | `--saldo-paper` | `#FFFFFF` | Elevated white inner cards, velocity widget, OCR module |
| `well` | `--saldo-well` | `#E8E6E0` | Double-bezel outer chassis wells, inactive LEDs |
| `track` | `--saldo-track` | `#ECEAE3` | Marquee band & pill confirmation track |
| `hairline` | `--saldo-hairline` | `#DFDDD6` | Crisp `1px` light structural borders |
| `obsidian` | `--saldo-obsidian` | `#141414` | Vault cards, floating nav, primary ink, download chamber (never `#000000`) |
| `obsidian-surface` | `--saldo-obsidian-surface` | `#1E1E20` | Dark keycaps, inner dark badges, dark download outer bezels, `SALDO°` footer watermark |
| `muted-graph` | `--saldo-muted` | `#6E6D68` | Secondary labels, dimmed `.00` decimals, subtitles |
| `whisper` | `--saldo-whisper` | `#9A9892` | Muted two-tone dark-mode italic headline accents & metadata |
| `emerald` | `--saldo-emerald` | `#22C55E` | Action circles (`Get APK ↗`), `COMMIT (=)`, live LED dots, `Thu` peak bar |
| `gold` / `gold-deep` / `gold-soft` | `--saldo-gold` | `#C9A24B` / `#8A691E` / `#F3E6C3` | Dedicated strictly to Solo-First Obligations, 16-LED progress, friend split bars |
| `coral` | `--saldo-coral` | `#F04438` | `CLR` hardware keypad reset key |

### Typography & Icons
- **Bundled Locally via npm (Zero CDN dependency):** `geist`, `@fontsource/instrument-serif`, `@fontsource/jetbrains-mono`.
- **Headline & UI (`font-headline` / `font-body`):** `Geist` (`-0.04em` hero tracking, `-0.05em` footer wordmark).
- **Editorial Marketing Accent (`font-serif`):** `Instrument Serif` italic (`accounted.`, `Zero guesswork.`, `Zero bloat.`). **Note for app build:** strictly keep `Instrument Serif` out of `apps/app/` utility views per `DESIGN.md` §3.
- **Financial & Telemetry (`font-mono`):** `JetBrains Mono` with mandatory `.tabular-nums` and dimmed `.00` decimal pairs.
- **Inline `<svg>` Icons:** Used exclusively for outward arrows, scanner reticle icon, mobile drawer toggle, and modal close — avoiding external icon font ligature flashes.

### Layout & Component Fidelity Notes
- **36-Tick Radial Sync Dial (`HeroSection.astro`):** Rendered with 36 individual SVG radial ticks around `(60, 60)` framing `SYNC` / `99.8%`.
- **Horizontal 16-LED Obligations Strip (`WorkbenchSection.astro`):** Laid out horizontally via `flex flex-row items-center justify-between` (`11` `#C9A24B` + `5` `#E8E6E0`) alongside proportional friend split bars for `Zain (+Rs 3,400)` and `Sara (+Rs 1,800)`.

---

## 3. Interactive Features & Cross-Component Contracts

1. **Three.js + GSAP Perforated Dot-Wave (`HeroDotWave.astro`)**:
   - Renders a `26×28` WebGL `THREE.Points` grid with a custom circular LED `ShaderMaterial` reacting to pointer coordinates via `gsap.to(...)` and `gsap.ticker`.
   - `pointer-events-none` on `#ledWaveCanvas` ensures zero interference with hero links/buttons.
   - Wrapped in `try/catch` with an automatic 2D `<canvas>` dot-wave fallback when WebGL is unavailable, plus `prefers-reduced-motion: reduce` support.
2. **Working Hardware Math Keypad → Journal Diff → Live Balance (`WorkbenchSection.astro` → `HeroSection.astro`)**:
   - Safe deterministic arithmetic tokenizer/evaluator (supports `+`, `-`, `*` / `×`, `/`, decimals, trailing-operator stripping — **no `eval`**).
   - Pressing `COMMIT (=)` updates `#calcDisplay`, `#journal-dr-amount` (`+Rs ...`), `#journal-cr-amount` (`-Rs ...`), keeps `BALANCED · Δ 0.00`, and dispatches:
     ```ts
     window.dispatchEvent(new CustomEvent("saldo:commit", { detail: { amount, expression } }));
     ```
   - `HeroSection.astro` listens for `saldo:commit` and updates `#hero-balance-whole` / `#hero-balance-dec` and `#vault-balance-whole` / `#vault-balance-dec` (`148250.00 - committedTotal`) with GSAP spring feedback.
3. **Zero-404 Platform Release & Verification Modal (`DownloadChamber.astro` + `src/data/releases.ts`)**:
   - Any element with `data-open-release="<id>"` (`android`, `web`, `ios`, `windows`, `macos`, `linux`, `checksums`, `license`) opens `#release-modal`.
   - Also supports programmatic `window.dispatchEvent(new CustomEvent("saldo:open-release", { detail: { target } }))`.

---

## 4. Platform CTA Setup & How to Wire Live Builds Later

Today, `apps/app/lib/main.dart` is still the stock Flutter counter template and zero compiled binaries or `.git` remotes exist locally. Therefore, `src/data/releases.ts` wires all 6 platform cards, `Get APK ↗`, Hero `Download v2.0`, `SHA-256 Checksums`, and `MIT License` to honest **Pre-Release / CI Pipeline Ready** manifests referencing exact targets from `.github/workflows/release-all.yml`, `.github/workflows/deploy-site.yml`, and `codemagic.yaml`:

| Target ID | Expected CI Artifact / Mount | Build Command |
|---|---|---|
| `android` | `app-arm64-v8a-release.apk` (`app-release.aab`) | `flutter build apk --release --split-per-abi` |
| `web` | `/app/` mount (via `deploy-site.yml`) & `saldo-web.tar.gz` | `flutter build web --release --base-href /app/` |
| `ios` | `saldo-ios-unsigned.zip` | `flutter build ios --release --no-codesign` |
| `windows` | `saldo-windows-x64.zip` | `flutter build windows --release` |
| `macos` | `saldo-macos.zip` | `flutter build macos --release` |
| `linux` | `saldo-linux-x64.tar.gz` | `flutter build linux --release` |

**When `apps/app/` ships its first release:**
1. Add optional `downloadUrl?: string` and `sha256?: string` fields to `PlatformRelease` in `apps/site/src/data/releases.ts`.
2. Point `web` directly to `/app/` once `.github/workflows/deploy-site.yml` copies `apps/app/build/web/*` into `apps/site/dist/app/`.
3. Point `android`, `ios`, `windows`, `macos`, and `linux` to the tagged GitHub Release asset URLs produced by `.github/workflows/release-all.yml`, and populate real SHA-256 checksums in `VERIFICATION_MODALS.checksums`.

---

## 5. Next-Step Handoff Context for Building `apps/app/`

1. **Authoritative Stack Alignment:** Note that `docs/PRD.md` references an earlier Expo/React Native/Clerk draft, whereas the active monorepo (`README.md`, `apps/app/pubspec.yaml`, `.github/workflows/ci.yml`, `deploy-site.yml`, `release-all.yml`, `supabase/`) is **Flutter `3.47.6` + Supabase (`SUPABASE_URL`, `SUPABASE_ANON_KEY`, `GOOGLE_WEB_CLIENT_ID` via `--dart-define`)**.
2. **Existing App Scaffolds:** `apps/app/lib/` currently contains empty module folders (`app/`, `core/`, `data/`, `ui/{auth,shell,ledger,add,plan,ai}`) alongside `main.dart` and native runner configs for all 6 targets (`com.harry.saldo`).
3. **Database & Edge Functions Ready in `supabase/`:** 8 SQL migrations (append-only `balance_entries` + RLS + Postgres RPCs) and `supabase/functions/ai-chat/index.ts` are already present in `supabase/`.
4. **Shared Visual Parity:** Reuse the exact `DESIGN.md` tokens (`#F3F2EE`, `#FFFFFF`, `#E8E6E0`, `#DFDDD6`, `#141414`, `#1E1E20`, `#6E6D68`, `#9A9892`, `#22C55E`, `#C9A24B`, `#F04438`, `Geist` + `JetBrains Mono` with `tabular-nums`, 36-tick radial dial, 7-day dot-matrix velocity chart, 3-tab floating obsidian dock + center emerald `+` trigger), keeping `Instrument Serif` restricted solely to `apps/site/`.
