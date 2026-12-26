# Saldo° v3 Phase 2 — Fold × Saldo° UI, Unified Search + Always-Confirm AI & Release Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use `superpowers:subagent-driven-development` to execute Tasks 4–7 sequentially, with an independent Task Reviewer + CodeRabbit (`code-reviewer`) audit gate after every task.

**Goal:** Deliver the complete Saldo° v3 consumer-fintech interface wired directly to the completed v3 Firebase/Accounting foundation (`AppScope`, `AuthController`, `LedgerController`, `PeopleController`), featuring the **Fold Money × Saldo°** Apple-motion visual system, **Unified Spotlight Search + Data-Grounded Always-Confirm AI Command Bar**, dedicated **People** (`1-on-1 Tabs` & `Splitwise Groups` with live sync), **Plan** (`Budgets` & `Packages`), rich **Profile & Analytics** (including **Last Month Recap** & interactive charts), **Minimalist Settings**, full legacy v2 cleanup, and free Vercel Web + Android APK release.

**Architecture:** Pure feature-first Flutter architecture under `apps/app/lib/features/` consuming `AppScope` (`AuthController`, `LedgerController`, `PeopleController`) and pure-Dart engines in `apps/app/lib/domain/` (`AccountingEngine`, `SplitEngine`, `AnalyticsEngine`, `SearchEngine`). Zero legacy Supabase or `ledger_notifier.dart` dependencies in any new file.

**Tech Stack:** Flutter 3 / Dart 3 (`^3.13.5`), `cupertino_icons`, `intl`, `http`, `url_launcher`, FlutterFire (`firebase_core`, `firebase_auth`, `cloud_firestore`, `google_sign_in`), custom lightweight Canvas/CustomPainter charts (no bloated chart packages), native MethodChannels (`saldo/media`, `saldo/notifications`).

---

## Global Constraints

1. **Visual System (`Fold Money` × `Saldo°` × `design-taste-frontend-v1`):**
   - **Forbidden:** Simple/default blue (`Colors.blue`, `#2196F3`, `#3B82F6`), AI purple/violet/neon glows, **any emojis** in UI strings/widgets/placeholders, pure `#000000` black, boxy monospace/terminal/code-type cards, bare `CircularProgressIndicator` loading screens (use warm skeleton shimmers).
   - **Required Tokens:** Alabaster canvas `#F7F7F4`, pure white floating borderless surfaces `#FFFFFF` with soft whisper shadow (`0 8px 24px rgba(17,19,18,0.04)`), obsidian charcoal ink `#111312`, muted sage-stone ink `#5C645E`, hairline `#E7E7E2`, tinted stone pill `#EFEFE9`, soft emerald tint `#E8F3EC`, Forest Emerald `#15803D` / `#16A34A` primary & positive accent, Warm Terracotta `#C2410C` outgoing/over-budget accent, Warm Amber `#B45309` warning accent.
   - **Apple-Grade Motion:** `BouncingScrollPhysics`, `CupertinoPageTransitionsBuilder`, tactile `0.97` press compression (`SaldoPressable`), animated sliding pill indicators (`SaldoSlidingTabs`), GPU-only transforms/opacity, `FontFeature.tabularFigures()` for every numeric value.
   - **Plain-English Labels Only:** Never expose CPA jargon (`JournalEntry`, `Counterparty`, `Debit`, `Credit`, `Equity`, `Posting`) in visible UI text.
2. **Concise Code Density:**
   - Every new/refactored Dart file MUST stay concise (`<= 320` lines target; hard cap `360` lines). No god files, no single-function micro-files.
3. **Accounting & AI Safety Invariants:**
   - Every AI mutation MUST pass through **Always Confirm First**: live ID-grounded ledger context → deterministic dry-run through `AccountingEngine` / `SplitEngine` → editable impact preview card → explicit user **Confirm** tap → **1-tap Undo** reversal.
   - Ambiguous AI requests MUST emit a `clarify` prompt with tappable chips instead of guessing.
   - 1-on-1 payables (`They paid` / `I owe`) and non-wallet group bills MUST NEVER mutate personal wallet balances unless the user explicitly selects a wallet.
   - NEVER bundle `GEMINI_API_KEY` into public static Flutter Web JS (`apps/site/dist/app/`). On Web or when no API key is present, `AiCommandEngine` uses its deterministic local parser + full-DB search cleanly.
4. **Verification Commands:**
   - Always run from `/mnt/a0d79cc5-6dd9-440b-b6fc-23c61c69d7e8/personal-projects/Saldo/apps/app` with `NO_PROXY=127.0.0.1,localhost no_proxy=127.0.0.1,localhost`:
     - `flutter analyze --no-pub` (0 issues)
     - `flutter test --no-pub` (100% pass)
   - Never run `adb install` without explicit user permission.

## Review Focus

- **Design Fidelity & Anti-Slop:** Verify zero blue/purple/emoji/pure-black regressions, generous whitespace, tabular numerals, smooth motion primitives, and 44x44px minimum touch targets.
- **Responsive Multi-Platform Safety:** Every screen verified at `360x800` (small phone), `390x844` (standard phone), `768x1024` (tablet), and `1280x800` (desktop/web) with zero `RenderFlex` overflows.
- **AI Accuracy & Confirm Gate:** Verify AI never mutates state before Confirm, resolves real contact/wallet/group IDs, asks tight clarifying chips when ambiguous, computes exact minor-unit shares via `SplitEngine`, and supports 1-tap Undo reversal.
- **File Density & Clean State:** Verify every new file stays `<= 360` lines, no derived state duplication, no unmounted `setState`, no leaked controllers/subscriptions, and clean removal of all legacy v2 files in Task 7.

---

## Task 4 — Fold × Saldo° Design System, Apple-Motion Primitives, 4-Tab Shell & Refreshed Auth/Onboarding

**Files:**
- Create: `apps/app/lib/core/theme.dart`
- Create: `apps/app/lib/features/shell/app_shell.dart`
- Create: `apps/app/lib/features/auth/welcome_screen.dart`
- Create: `apps/app/lib/features/auth/auth_forms.dart` (Login + Sign Up + Email Link in one cohesive file)
- Create: `apps/app/lib/features/auth/onboarding_screen.dart` (Minimal 4-step swipeable onboarding: Currency → Billing Cycle → Starting Wallet → Ready)
- Modify: `apps/app/lib/main.dart` (wire `SaldoApp` to v3 `SaldoV3Theme`, `AppScope`, v3 Auth/Onboarding gate, and v3 `AppShell`; keep legacy files compiling until Task 7 cleanup or migrate root tests cleanly)
- Test: `apps/app/test/features/auth_and_shell_test.dart`

**Key Interfaces:**
- `SaldoColors` (`canvas`, `surface`, `surfaceMuted`, `ink`, `inkMuted`, `inkWhisper`, `hairline`, `emerald`, `emeraldSoft`, `terracotta`, `terracottaSoft`, `amber`, `amberSoft`)
- `SaldoTheme.light()` (`ThemeData` with `CupertinoPageTransitionsBuilder`, `BouncingScrollPhysics` scroll behavior, warm alabaster scaffold, clean sans typography with tabular numeral helpers)
- Motion & surface primitives in `lib/core/theme.dart`: `SaldoCard` (borderless white card with whisper shadow), `SaldoPressable` (`0.97` spring scale + light haptic), `SaldoSlidingTabs` (smooth animated pill selector), `SaldoSkeleton` (warm shimmer placeholder), `SaldoSheet` (rounded top drag-handle sheet), `SaldoEmptyState` (calm editorial empty state with zero emojis).
- `AppShell`: 4 labeled bottom tabs (`Home`, `People`, `Plan`, `Profile`) + tactile center `+` Quick Add button on mobile, adapting cleanly into a slim side rail on wide desktop (`>= 840px`) viewports; accepts optional tab-body builders so Task 4 can ship clean placeholders that Tasks 5–7 replace seamlessly.

**Steps (TDD):**
1. Write `apps/app/test/features/auth_and_shell_test.dart` testing:
   - Theme tokens contain zero blue/purple/pure-black defaults.
   - Welcome → Guest mode persists and opens minimal 4-step Onboarding → completes into `AppShell` (and reopening Guest does NOT re-prompt onboarding).
   - Email Sign-In / Sign-Up validation & Google Sign-In button wiring through mocked `BackendGateway`.
   - `AppShell` tab switching (`Home`, `People`, `Plan`, `Profile`), center `+` callback, and zero overflow across `360x800`, `390x844`, `768x1024`, and `1280x800`.
2. Implement `lib/core/theme.dart`, `lib/features/auth/{welcome_screen,auth_forms,onboarding_screen}.dart`, and `lib/features/shell/app_shell.dart` keeping each file `<= 320` lines.
3. Wire `lib/main.dart` cleanly to v3 `AppScope` and `SaldoTheme.light()` (keeping `SaldoApp` constructor test-friendly with injectable `v3AuthController`, `v3LedgerController`, `v3PeopleController`).
4. Run `flutter analyze --no-pub && NO_PROXY=127.0.0.1,localhost no_proxy=127.0.0.1,localhost flutter test --no-pub test/features/auth_and_shell_test.dart`.
5. Commit + run Task Reviewer + CodeRabbit (`code-reviewer`) review & fix loop.

---

## Task 5 — Home Feed, Filters, Quick Add, Plan (`Budgets` | `Packages`) & Unified Spotlight Search + Always-Confirm AI Engine

**Files:**
- Create: `apps/app/lib/domain/search_engine.dart` (Pure Dart: 0 ms full-DB search across entries, wallets, contacts, groups, budgets, packages + natural month/date parsing + structured `LedgerFilter` for wallet, category, type, date range, min/max amount)
- Create: `apps/app/lib/data/ai_command_engine.dart` (Live ID-grounded ledger context builder, strict typed `AiActionDraft` union for full CRUD, deterministic local entity resolver & offline/Web command parser, live Gemini multimodal REST caller when `GEMINI_API_KEY` is configured on non-Web, `dryRunPreview()` using `AccountingEngine`/`SplitEngine`, and `applyConfirmed()` returning an undoable receipt)
- Create: `apps/app/lib/features/command/command_sheet.dart` (Unified Spotlight Search + Always-Confirm AI sheet: instant live search results while typing, tappable filter chips, camera/gallery receipt scan trigger, Ask/Run AI command mode, tight `clarify` question chips, **editable Always-Confirm impact preview card** showing exact shares/wallet delta, and 1-tap Undo after confirm)
- Create: `apps/app/lib/features/home/home_screen.dart` (Top Spotlight Search/AI Bar with receipt scan icon + `Split` shortcut button beside it, Fold borderless Net Balance hero, horizontal Wallet pills, People Net balance chip, timeframe selector, Filter sheet trigger, staggered day-grouped entries with tap-to-inspect/edit/void/undo)
- Create: `apps/app/lib/features/home/entry_sheets.dart` (Filter bottom sheet + Entry detail/edit/void bottom sheet + Add/Edit Wallet sheet)
- Create: `apps/app/lib/features/quick_add/quick_add_sheet.dart` (Fast arithmetic keypad via `Money.evaluateExpression`, Expense / Income / Transfer / 1-on-1 Tab / Split modes, wallet & category pills, date picker)
- Create: `apps/app/lib/features/planning/plan_screen.dart` (Animated sliding toggle: `Budgets` with category pacing bars linked to true spend | `Packages` with recurring subscriptions, next-due countdown, 1-tap "Mark Paid", and add/edit sheets)
- Modify: `apps/app/lib/features/shell/app_shell.dart` (wire `HomeScreen`, `PlanScreen`, `QuickAddSheet`, and `Split` shortcut navigation)
- Test: `apps/app/test/domain/search_engine_test.dart`
- Test: `apps/app/test/data/ai_command_engine_test.dart`
- Test: `apps/app/test/features/home_plan_command_test.dart`

**Key Interfaces:**
- `LedgerFilter({String query, String? walletId, String? category, String? entryKind, DateTime? startDate, DateTime? endDate, int? minMinor, int? maxMinor})`
- `SearchEngine.search({required LedgerViewState ledger, required PeopleState people, required LedgerFilter filter})` → `SearchResults` (entries, contacts, groups, wallets, budgets, packages, matched total).
- `AiCommandEngine.analyze({required String prompt, required LedgerViewState ledger, required PeopleState people, PickedReceiptImage? receipt, List<AiTurn> history})` → `AiProposal` (`answer`, `clarify(question, options)`, or `confirm(AiActionDraft, AiImpactPreview)`).
- `AiCommandEngine.executeConfirmed({required AiActionDraft draft, required LedgerController ledger, required PeopleController people})` → `AiExecutionResult` (with `undo()` callback using `AccountingEngine.buildReversal` / `voidEntry`).
- Edit support on `LedgerController`: editing an existing entry appends a reversal for the old entry + commits the corrected entry cleanly so double-entry integrity is never broken.

**Steps (TDD):**
1. Write unit tests in `search_engine_test.dart` (full-DB search across all entity types, month name queries like `"February"`, `"last month"`, structured amount/wallet/category/type filters) and `ai_command_engine_test.dart` (ID-grounded context injection, split accuracy with payer + equal/exact/%/shares, `keepSeparate` vs `walletId`, disambiguation `clarify` chips for duplicate names or loan-vs-settlement, mocked Gemini JSON + offline local parser, **never mutates before confirm**, and 1-tap Undo reversal).
2. Implement `search_engine.dart` and `ai_command_engine.dart`.
3. Write widget tests in `home_plan_command_test.dart` covering Home Spotlight bar + `Split` shortcut, filter sheet, Quick Add keypad expression math (`1200+350`), Plan Budgets & Packages toggle, and full Search → AI Confirm Card (edit pill + Confirm + Undo) flow across mobile & desktop sizes.
4. Implement `command_sheet.dart`, `home_screen.dart`, `entry_sheets.dart`, `quick_add_sheet.dart`, `plan_screen.dart`, and wire into `app_shell.dart`.
5. Run `flutter analyze --no-pub` and full relevant tests.
6. Commit + run Task Reviewer + CodeRabbit (`code-reviewer`) review & fix loop.

---

## Task 6 — Dedicated `People` Hub (`1-on-1 Tabs` & `Splitwise Groups`) with Live Multi-User Sync & Invites

**Files:**
- Create: `apps/app/lib/features/people/people_screen.dart` (Clean top summary strip: `Owed to you` / `You owe` / `Net`, `SaldoSlidingTabs` switching `1-on-1 Tabs` | `Groups`, Join Invite button, Create Person/Group FABs, live-sync status badge)
- Create: `apps/app/lib/features/people/person_tab_screen.dart` (Two-sided running timeline for a single friend, big signed net balance hero, 1-tap `I paid` / `They paid` / `Settle up` sheets with explicit *"Keep outside my wallets"* default vs *"Deduct/deposit from wallet"* toggle, plus **Share Live Tab** invite code sheet)
- Create: `apps/app/lib/features/people/group_detail_screen.dart` (Group balance bars per member, **Simplified Debts ("Who pays whom")** card with 1-tap Settle, chronological group bills list, and **Invite Friends** live share sheet)
- Create: `apps/app/lib/features/people/split_composer_sheet.dart` (Reachable from both Home top `Split` shortcut and `People` tab: supports 1-on-1 or Group split, **Equal / Exact / % / Shares** live validated tabs, Payer picker, *"Deduct from wallet"* vs *"Keep outside wallets"* switch, live per-person breakdown preview)
- Modify: `apps/app/lib/features/shell/app_shell.dart` & `apps/app/lib/features/home/home_screen.dart` (wire `PeopleScreen` tab and top `Split` shortcut to `SplitComposerSheet`)
- Test: `apps/app/test/features/people_and_splits_test.dart`

**Steps (TDD):**
1. Write `people_and_splits_test.dart` verifying:
   - Adding a 1-on-1 payable (*"Ali paid Rs 600"*) updates Ali's tab to `-Rs 600` while **leaving main Cash/Bank wallet untouched**.
   - Settling with Ali *outside wallets* zeros Ali's tab without touching Cash/Bank; settling *from Bank* deducts Bank cleanly.
   - Creating a Splitwise group, adding bills across **Equal, Exact, %, and Shares** modes, verifying live validation rejects mismatched sums, verifying **Simplified Debts ("Who pays whom")** renders exact minimum transfers.
   - Creating and accepting a live invite code via mocked `BackendGateway` updates `sharedTabs`/`sharedGroups` reactively.
   - Zero overflow across `360x800`, `390x844`, `768x1024`, `1280x800`.
2. Implement `people_screen.dart`, `person_tab_screen.dart`, `group_detail_screen.dart`, and `split_composer_sheet.dart` (each `<= 320` lines).
3. Wire into `app_shell.dart` and `home_screen.dart`.
4. Run `flutter analyze --no-pub` and tests.
5. Commit + run Task Reviewer + CodeRabbit (`code-reviewer`) review & fix loop.

---

## Task 7 — Rich `Profile & Analytics` Hub, Minimalist `Settings`, Legacy v2 Cleanup, Multi-Agent Audit & Free Vercel Release

**Files:**
- Modify: `apps/app/lib/domain/analytics_engine.dart` (add pure-Dart `computeLastMonthRecap(entries, now, monthStartDay)` returning last cycle's income, expense, net savings, top categories, transaction count, and month-over-month % delta vs current & prior cycle)
- Create: `apps/app/lib/features/profile/analytics_charts.dart` (Lightweight GPU-friendly `CustomPainter` charts in Fold × Saldo° palette: Weekly 7-day bar chart, Monthly cashflow trend spark/bars, Category horizontal breakdown bars — zero blue/purple, interactive tap tooltips)
- Create: `apps/app/lib/features/profile/profile_screen.dart` (Top Identity card with avatar initials, sync indicator, and Minimal Settings gear; underneath: **Net Worth** breakdown card, **Weekly / Monthly / Custom** segmented analytics with charts & category breakdown, and **Last Month Recap** card summarizing what happened last month)
- Create: `apps/app/lib/features/profile/settings_screen.dart` (Minimalist essentials only: Currency, Month Start Day, Compulsory Always-On Daily Reminders timing + test ping via `NotificationService`, JSON Backup Export/Import, CSV Export, Cloud Sync Retry, Free `version.json` Update Checker, and Sign Out / Upgrade Guest Account)
- Modify: `apps/app/lib/main.dart` (remove all legacy `legacy.SaldoScope` / `legacy.AuthController` / `legacy.LedgerController` references — pure v3!)
- Delete legacy v2 files (no longer imported anywhere):
  - `apps/app/lib/core/env/env.dart`, `apps/app/lib/core/format/money_format.dart`, `apps/app/lib/core/math/expression_evaluator.dart`, `apps/app/lib/core/theme/saldo_theme.dart`
  - `apps/app/lib/data/models/ledger_models.dart`, `apps/app/lib/data/state/ledger_notifier.dart`, `apps/app/lib/data/services/supabase_service.dart`, `apps/app/lib/data/services/ai_copilot_service.dart`, `apps/app/lib/data/services/doh_http_client_*.dart`, `apps/app/lib/data/services/network_error_*.dart`
  - `apps/app/lib/ui/**` (all legacy v2 screens)
  - Obsolete v2-only tests that import deleted `ledger_notifier.dart` / `supabase_service.dart` (after ensuring every invariant — Welcome gate, Guest persistence, Guest-to-user auto-merge, offline sync queue, JSON/CSV backup, reminders, multi-platform responsiveness — is covered by v3 tests!)
- Test: `apps/app/test/domain/last_month_recap_test.dart`
- Test: `apps/app/test/features/profile_settings_responsive_test.dart`

**Steps (TDD & Final Release Gates):**
1. Write `last_month_recap_test.dart` and `profile_settings_responsive_test.dart` (covering Weekly/Monthly/Custom analytics, Last Month Recap deltas, Net Worth card, Minimalist Settings JSON/CSV export, Always-On Reminders, and all 4 viewport sizes `360x800`, `390x844`, `768x1024`, `1280x800`).
2. Extend `analytics_engine.dart` and implement `analytics_charts.dart`, `profile_screen.dart`, and `settings_screen.dart`.
3. Wire `ProfileScreen` into `app_shell.dart`, simplify `main.dart` to pure v3 `AppScope`, and delete all legacy v2 files cleanly.
4. Run full verification suite:
   - `flutter analyze --no-pub` (0 issues)
   - `NO_PROXY=127.0.0.1,localhost no_proxy=127.0.0.1,localhost flutter test --no-pub` (100% pass)
   - Verify line counts across all `lib/` files (`wc -l`).
5. Run multi-agent final quality gates:
   - `flutter_a11y_agent` full UI accessibility audit (WCAG 4.5:1 contrast, 44x44px touch targets, semantic labels).
   - Independent Task Reviewer + **whole-branch CodeRabbit (`code-reviewer` against `main`)** review & fix loop until zero Critical/Major/Important issues remain.
6. Build & Free Vercel Deploy (without bundling `GEMINI_API_KEY` into Web JS):
   - Build Flutter Web `/app/` (`flutter build web --release --base-href /app/ --no-pub` passing only Firebase public client vars, never `GEMINI_API_KEY`).
   - Build Android `arm64-v8a` release APK (`ANDROID_HOME="$HOME/Android/Sdk" ANDROID_SDK_ROOT="$HOME/Android/Sdk" flutter build apk --release --split-per-abi --no-pub --dart-define-from-file=.env.json`).
   - Copy APK + SHA-256 + updated `version.json` + `/app/` bundle into `apps/site/public/` and deploy free to Vercel (`https://saldo-finance-iota.vercel.app`), verifying HTTP 200 on `/`, `/app/`, `/auth/callback/`, `/version.json`, and APK download.
   - Remind user about keystore SHA-1 for Pixel 7 Google Sign-In and **ask before running `adb install`**.
