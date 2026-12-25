# Saldo° v3 Foundation (Tasks 1–3) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Provision a new Firebase Spark backend (Auth + Firestore + live multi-user Security Rules), implement the pure-Dart double-entry accounting & Splitwise core (`lib/domain/`), and replace the monolithic Supabase/state files with a lean FlutterFire + Pure REST gateway and modular controllers (`lib/data/` + `lib/state/`).

**Architecture:** `lib/domain/` holds zero-dependency immutable models (`int amountMinor` integer money, 5-class Chart of Accounts, append-only `JournalEntry` + balanced `Posting`s, `Counterparty` 1-on-1 tabs, Splitwise allocator & min-cash-flow debt simplifier). `lib/data/` exposes one `BackendGateway` backed by FlutterFire Native SDKs (`firebase_core`, `firebase_auth`, `cloud_firestore`, `google_sign_in`) on Android/iOS/Web/macOS/Windows and a Pure REST adapter (`package:http`) on Linux/tests, plus local offline persistence and mutation queue. `lib/state/` splits the 2,922-line `ledger_notifier.dart` into concise focused controllers (`AuthController`, `LedgerController`, `PeopleController`), preserving compatibility with existing UI until Tasks 4–7 refresh the UI.

**Tech Stack:** Flutter (Dart `^3.13.5`), `firebase_core`, `firebase_auth`, `cloud_firestore`, `google_sign_in`, `http`, `intl`, `url_launcher`, Firebase CLI (via Node `v22.23.4`), CodeRabbit CLI (`code-reviewer` subagent).

**Spec:** `/home/harry/.gemini/antigravity/brain/42ba8cac-50e3-4d25-b3fe-c814a9cc9b95/saldo_accounting_architecture.md`

*(Note: Tasks 4–7 — Visual Design System, Navigation Overhaul, Screen Refactors, and Final Hosting/APK Release — live in a separate UI plan once the user supplies their visual reference photo/video.)*

## Global Constraints

- **High Concise Code Density:** Keep every new file focused (**150–350 lines** target). Do not create single-function wrapper files, redundant derived state, or verbose boilerplate.
- **No Accounting Jargon in User-Facing Strings:** Use *Wallet*, *Card / Loan*, *Person Tab*, *Group Bill*, *Category*, *Starting balance*, *Settled outside*, *Undo* — never *Debit*, *Credit*, *Journal*, or *Posting* in UI strings or error messages.
- **Exact Integer Minor Units:** Store all money amounts as `int amountMinor` (e.g., paisa/cents, `minorUnits = 2` for PKR/USD, `0` for JPY). Never store balances or postings as `double`.
- **Append-Only Ledger:** Every posted `JournalEntry` MUST satisfy `sum(postings.amountMinor) == 0`. Edits/deletes append a `Reversal` entry (`reversesEntryId`) instead of mutating or hard-deleting posted records.
- **100% Free Firebase Spark Tier:** No Cloud Functions / Blaze billing dependencies. Materialize wallet balances and monthly rollups (`users/{uid}/rollups/{YYYY-MM}`) inside atomic client Firestore batches.
- **Multi-Platform Web Safety:** Never call `GoogleSignIn.instance.initialize()` or `GoogleSignIn.instance.signOut()` on Web (`kIsWeb`); use `FirebaseAuth.instance.signInWithPopup(GoogleAuthProvider())` on Web.
- **Quality Gate per Task:** Every task ends with `flutter analyze --no-pub`, `flutter test --no-pub` passing with 0 failures, AND a `code-reviewer` (CodeRabbit) review with all high/critical findings resolved.
- **Zero Secrets in Git:** Never commit `.env.json`, `google-services.json`, `GoogleService-Info.plist`, or tokens.

## Review Focus

1. **Uneven split remainder drift:** Splitting `100000` minor units (`Rs 1,000.00`) 3 ways or by percentages (`33.33% / 33.33% / 33.34%`) must sum to `100000` exactly with zero lost/gained paisa -> pinned in Task 2 (`test/domain/split_engine_test.dart`).
2. **Payable / 1-on-1 tab leaking into Cash Wallet:** Recording *"Ali paid Rs 600 for my lunch"* or *"Settled outside Saldo"* must produce zero postings on any `Asset` wallet account -> pinned in Task 2 (`test/domain/accounting_engine_test.dart`).
3. **Concurrent offline edits on live shared tab/group:** Two members appending entries offline must preserve both entries and derive identical net balances on merge/recompute without overwriting each other -> pinned in Task 3 (`test/data/sync_and_shared_tabs_test.dart`).
4. **Firestore unauthorized access or invite hijack:** Non-members cannot read/write `shared_tabs/{id}` or `shared_groups/{id}`, cannot mutate/delete posted `journal` or `entries` documents, and cannot add arbitrary UIDs via `invites/{code}` -> pinned in Task 1 (`firestore.rules` + rule verification tests).
5. **Flutter Web Google Sign-In hang/logout crash:** Initializing or signing out of `FirebaseAuthGateway` under `kIsWeb == true` must bypass `GoogleSignIn.instance` completely -> pinned in Task 3 (`test/data/firebase_auth_gateway_test.dart`).

---

### Task 1: Brand-New Firebase Project, Live Multi-User Firestore Rules & FlutterFire Config

**Files:**
- Create: `firebase.json`
- Create: `.firebaserc`
- Create: `firestore.rules`
- Create: `firestore.indexes.json`
- Create: `apps/app/lib/core/config.dart`
- Modify: `.gitignore` (ensure `google-services.json`, `GoogleService-Info.plist`, `firebase_options.dart` handling is explicit)
- Modify: `apps/app/pubspec.yaml` (add `firebase_core`, `firebase_auth`, `cloud_firestore`, `google_sign_in`)
- Modify: `apps/app/android/settings.gradle.kts`, `apps/app/android/app/build.gradle.kts` (Google Services Gradle plugin + `minSdk >= 23`)
- Test: `apps/app/test/core/config_and_rules_test.dart`

**Interfaces:**
- Consumes: Authenticated Firebase CLI (`PATH="$HOME/.nvm/versions/node/v22.23.4/bin:$PATH" npx -y firebase-tools@latest`)
- Produces:
  - Configured Firebase project **`saldo-32bad`** on Spark tier with Auth (Email/Password, Google) & Cloud Firestore provisioned
  - Deployed `firestore.rules` covering `users/{uid}/**`, `shared_tabs/{tabId}/**`, `shared_groups/{groupId}/**`, `invites/{code}`
  - `class AppConfig` in `apps/app/lib/core/config.dart` exposing `firebaseProjectId`, `firebaseWebApiKey`, `firebaseAppId`, `googleWebClientId`, `isFirebaseConfigured`, `authRedirectUri({required bool isWeb})`

- [ ] **Step 1: Verify Firebase CLI auth & link `saldo-32bad`**
  - Run `PATH="$HOME/.nvm/versions/node/v22.23.4/bin:$PATH" npx -y firebase-tools@latest projects:list --non-interactive`.
  - Use existing project ID **`saldo-32bad`** (create `.firebaserc` pointing `default` to `saldo-32bad`).
  - Register Android (`com.harry.saldo`) and Web apps via `apps:create ANDROID com.harry.saldo --project saldo-32bad` and `apps:create WEB "Saldo Web" --project saldo-32bad`, and fetch SDK config into ignored local config / `.env.json` (never printed).

- [ ] **Step 2: Author `firebase.json`, `.firebaserc`, `firestore.indexes.json`, and strict `firestore.rules`**
  - `firebase.json`: configures `firestore` (`rules`, `indexes`) and `auth.providers` (`emailPassword: true`, `googleSignIn` with `saldo-finance-iota.vercel.app` & `<project>.firebaseapp.com/__/auth/handler`).
  - `firestore.rules`:
    - `users/{uid}/{sub=**}`: `request.auth != null && request.auth.uid == uid`; on `users/{uid}/journal/{entryId}` allow `read, create` only (disallow `update, delete` except marking `status == 'voided'` via explicit reversal rule) and validate `request.resource.data.postings is list && request.resource.data.postings.size() >= 2`.
    - `shared_tabs/{tabId}` & `shared_groups/{groupId}`: `read` if `request.auth.uid in resource.data.memberUids`; `create` if `request.auth.uid in request.resource.data.memberUids`; `update` if already a member OR joining via a valid unclaimed `invites/{inviteCode}` doc (`exists(/databases/$(database)/documents/invites/$(request.resource.data.lastInviteCode))`) adding ONLY `request.auth.uid` to `memberUids`.
    - `shared_tabs/{tabId}/entries/{entryId}` & `shared_groups/{groupId}/entries/{entryId}`: `read, create` only for `request.auth.uid in get(...).data.memberUids`; `update, delete: if false` (strictly append-only).
    - `invites/{code}`: `get` for signed-in users (`list: if false` to prevent scraping); `create` only by member of `targetId`; `update` only to claim (`claimedByUid == request.auth.uid && resource.data.claimedByUid == null`).

- [ ] **Step 3: Deploy Auth, Firestore database (`(default)`), rules, and indexes to the new project**
  - Run `PATH="$HOME/.nvm/versions/node/v22.23.4/bin:$PATH" npx -y firebase-tools@latest firestore:databases:create "(default)" --location=asia-south1 --project <PROJECT_ID> --non-interactive` (if not already created), then `deploy --only firestore,auth --project <PROJECT_ID> --non-interactive`.
  - Expected: `Deploy complete!` with active Firestore rules and Auth providers.

- [ ] **Step 4: Write failing test `apps/app/test/core/config_and_rules_test.dart`**
  - Tests `AppConfig.authRedirectUri(isWeb: true)` returns `https://saldo-finance-iota.vercel.app/app/` and `AppConfig.authRedirectUri(isWeb: false)` returns `saldo://auth-callback`.
  - Tests `firestore.rules` file contains required non-member denial, append-only `entries`, and `list: if false` on `invites`.

- [ ] **Step 5: Run test to verify failure, then implement `apps/app/lib/core/config.dart`, add FlutterFire deps to `pubspec.yaml`, and wire Android Gradle**
  - Run `flutter pub get` (requires network; verify zero version conflicts), wire `com.google.gms.google-services` in `android/settings.gradle.kts` & `android/app/build.gradle.kts` (`minSdk = maxOf(flutter.minSdkVersion, 23)`).

- [ ] **Step 6: Verify & CodeRabbit Review Gate**
  - Run: `cd apps/app && flutter analyze --no-pub && NO_PROXY=127.0.0.1,localhost no_proxy=127.0.0.1,localhost flutter test --no-pub`
  - Expected: `No issues found!` and all tests pass.
  - Dispatch `code-reviewer` subagent on Task 1 diff; fix any high/critical findings before moving to Task 2.

---

### Task 2: Pure-Dart Double-Entry Accounting & Splitwise Core (`lib/domain/` + `lib/core/money.dart`)

**Files:**
- Create: `apps/app/lib/core/money.dart`
- Create: `apps/app/lib/domain/models.dart`
- Create: `apps/app/lib/domain/accounting_engine.dart`
- Create: `apps/app/lib/domain/split_engine.dart`
- Create: `apps/app/lib/domain/analytics_engine.dart`
- Test: `apps/app/test/domain/accounting_engine_test.dart`
- Test: `apps/app/test/domain/split_engine_test.dart`
- Test: `apps/app/test/domain/analytics_engine_test.dart`

**Interfaces:**
- Consumes: Dart stdlib + `package:intl` (zero Flutter, zero HTTP, zero Firebase imports in `lib/domain/`)
- Produces:
  - `Money` helpers (`parseToMinor`, `formatMinor`, `formatCompactMinor`, `minorScale(String currency)`) in `lib/core/money.dart`
  - Enums & Models in `lib/domain/models.dart`:
    - `enum AccountClass { asset, liability, counterparty, income, expense, equity }`
    - `enum SplitMode { equal, exact, percentage, shares }`
    - `enum EntryStatus { posted, voided }`
    - `class LedgerAccount` (`id`, `name`, `accountClass`, `subtype`, `currency`, `balanceMinor`, `isPrimary`, `includeInTotal`, `colorValue`)
    - `class Counterparty` (`id`, `name`, `linkedUid`, `sharedTabId`, `currency`, `balanceMinor`, `note`)
    - `class SharedGroup` (`id`, `name`, `memberIds`, `memberNames`, `currency`, `isSharedLive`)
    - `class Posting` (`accountId`, `accountClass`, `amountMinor`, `currency`, `baseAmountMinor`, `fxRate`, `counterpartyId`)
    - `class JournalEntry` (`id`, `occurredAt`, `memo`, `category`, `postings`, `status`, `groupId`, `sharedTabId`, `reversesEntryId`, `createdByUid`)
    - `class BudgetLimit`, `class RecurringPlan`, `class MonthlyRollup`, `class SettlementTransfer`
  - `AccountingEngine` in `lib/domain/accounting_engine.dart`:
    - `static void assertBalanced(List<Posting> postings)`
    - `static JournalEntry buildExpense({required String id, required int amountMinor, required String currency, required String category, required String memo, required DateTime occurredAt, String? walletId, String? paidByCounterpartyId, String? groupId, String? sharedTabId})`
    - `static JournalEntry buildIncome(...)`
    - `static JournalEntry buildTransfer(...)`
    - `static JournalEntry buildDirectTabCharge({required String id, required String counterpartyId, required int amountMinor, required bool youPaid, required bool countAsExpense, String? walletId, String? category, ...})`
    - `static JournalEntry buildSettlement({required String id, required String counterpartyId, required int amountMinor, required bool youPaidThem, String? walletId, String? groupId, String? sharedTabId, ...})`
    - `static JournalEntry buildReversal({required String id, required JournalEntry original, required DateTime occurredAt})`
    - `static Map<String, int> recomputeBalancesMinor(Iterable<JournalEntry> entries)`
    - `static ({int availableMinor, int receivablesMinor, int payablesMinor, int netWorthMinor}) computeSummary(...)`
  - `SplitEngine` in `lib/domain/split_engine.dart`:
    - `static Map<String, int> allocate({required int totalMinor, required List<String> participantIds, required SplitMode mode, Map<String, num> weightsOrValues = const {}, String? remainderReceiverId})`
    - `static JournalEntry buildGroupBill(...)`
    - `static List<SettlementTransfer> simplifyDebts(Map<String, int> netBalancesMinor)`
  - `AnalyticsEngine` in `lib/domain/analytics_engine.dart`:
    - `static MonthlyRollup computeMonthlyRollup(Iterable<JournalEntry> entries, DateTime cycleStart, DateTime cycleEnd)`
    - `static ({int incomeMinor, int expenseMinor, Map<String, int> byCategoryMinor, List<int> dailyExpenseMinor}) computeWeeklySummary(...)`

- [ ] **Step 1: Write failing tests for `AccountingEngine`, `SplitEngine`, and `AnalyticsEngine`**
  - `accounting_engine_test.dart`:
    - `expense_from_wallet_balances_to_zero`
    - `ali_paid_lunch_keeps_cash_wallet_untouched_and_tracks_payable_and_expense` (pins Review Focus #2)
    - `settling_ali_from_bank_does_not_double_count_expense`
    - `settling_ali_outside_wallets_posts_to_equity_and_leaves_wallets_untouched`
    - `reversal_entry_cancels_original_balance_impact_exactly`
    - `recompute_balances_matches_net_worth_formula`
  - `split_engine_test.dart`:
    - `equal_split_100000_across_3_sums_to_exact_100000` (`33334 + 33333 + 33333`, pins Review Focus #1)
    - `percentage_split_hamilton_method_sums_to_exact_total`
    - `exact_and_shares_modes_validate_and_allocate_deterministically`
    - `group_dinner_3000_only_counts_users_1000_share_as_expense`
    - `debt_simplifier_reduces_chain_A_to_B_to_C_into_single_transfer`
  - `analytics_engine_test.dart`:
    - `monthly_rollup_ignores_transfers_and_settlements_and_voided_reversals`
    - `weekly_summary_returns_7_daily_buckets_and_category_totals`

- [ ] **Step 2: Run tests to confirm all 3 files fail before implementation**
  - Run: `cd apps/app && NO_PROXY=127.0.0.1,localhost no_proxy=127.0.0.1,localhost flutter test --no-pub test/domain/`
  - Expected: FAIL (target URI doesn't exist).

- [ ] **Step 3: Implement `lib/core/money.dart` and `lib/domain/*.dart` (parallelizable across subagents)**
  - Keep every file under ~280 lines, pure Dart, immutable, `assertBalanced` enforced inside every builder.

- [ ] **Step 4: Run full domain tests + analyzer + CodeRabbit review gate**
  - Run: `cd apps/app && flutter analyze --no-pub && NO_PROXY=127.0.0.1,localhost no_proxy=127.0.0.1,localhost flutter test --no-pub`
  - Expected: `No issues found!`, all existing + new domain tests pass.
  - Dispatch `code-reviewer` subagent on `lib/core/money.dart` + `lib/domain/`; resolve all findings.

---

### Task 3: FlutterFire + Pure REST `BackendGateway`, Live Shared Sync & Modular Controllers (`lib/data/` + `lib/state/`)

**Files:**
- Create: `apps/app/lib/data/backend_gateway.dart` (abstract `BackendGateway` + shared DTOs)
- Create: `apps/app/lib/data/firebase_native_gateway.dart` (FlutterFire Auth + Firestore + real-time `snapshots()` for `shared_tabs` & `shared_groups` + Web-safe `GoogleSignIn`)
- Create: `apps/app/lib/data/firebase_rest_gateway.dart` (Pure REST Firebase Auth + Firestore batch commit adapter for Linux/tests)
- Create: `apps/app/lib/data/local_store.dart` (scoped JSON cache, pending mutation queue, Guest-to-User merge, JSON import/export + CSV export)
- Create: `apps/app/lib/state/auth_controller.dart`
- Create: `apps/app/lib/state/ledger_controller.dart`
- Create: `apps/app/lib/state/people_controller.dart`
- Create: `apps/app/lib/state/app_scope.dart`
- Modify: `apps/app/lib/main.dart` (initialize Firebase cleanly on supported platforms, fallback to REST gateway on Linux/unconfigured, mount `AppScope`)
- Test: `apps/app/test/data/firebase_auth_gateway_test.dart`
- Test: `apps/app/test/data/sync_and_shared_tabs_test.dart`
- Test: `apps/app/test/state/modular_controllers_test.dart`

**Interfaces:**
- Consumes: `AppConfig` (Task 1), `lib/domain/*` (Task 2), `LocalPrefs`, `DohFallbackHttpClient`
- Produces:
  - `abstract class BackendGateway`:
    - Auth: `signInWithEmail`, `signUpWithEmail`, `signInWithGoogle`, `sendEmailSignInLink`, `signOut`, `currentSession`, `authChanges`
    - Personal Ledger: `fetchPersonalSnapshot(String uid)`, `commitJournalBatch({required String uid, required JournalEntry entry, required Map<String, int> accountDeltasMinor, required MonthlyRollup? rollupDelta})`, `upsertAccount`, `upsertBudget`, `upsertSubscription`, `upsertContact`
    - Live Multi-User Sharing: `createSharedTab`, `createSharedGroup`, `createInvite`, `acceptInvite(String code)`, `watchSharedTabs(String uid)`, `watchSharedGroups(String uid)`, `watchSharedEntries({required String kind, required String targetId})`, `appendSharedEntry(...)`
  - `AuthController`, `LedgerController`, `PeopleController`, `AppScope` (clean, <=300 lines each, replacing `ledger_notifier.dart` once Tasks 5–6 complete UI migration)

- [ ] **Step 1: Write failing tests for REST gateway, Web-safe Auth, live shared tab merge, and modular controllers**
  - `firebase_auth_gateway_test.dart`:
    - `web_platform_skips_google_sign_in_init_and_sign_out` (pins Review Focus #5)
    - `rest_gateway_signs_in_and_refreshes_expired_id_token`
  - `sync_and_shared_tabs_test.dart`:
    - `offline_journal_entries_queue_and_flush_atomically_on_reconnect`
    - `concurrent_offline_shared_tab_entries_merge_without_balance_loss` (pins Review Focus #3)
    - `invite_accept_joins_shared_tab_and_streams_remote_entries`
    - `json_export_and_import_roundtrip_preserves_minor_units_and_contacts`
    - `csv_export_emits_valid_ledger_rows`
  - `modular_controllers_test.dart`:
    - `guest_onboarding_runs_once_then_skips_on_reentry`
    - `guest_data_auto_merges_into_signed_in_user`
    - `people_controller_1on1_tab_and_group_simplification_stay_isolated_from_wallets`

- [ ] **Step 2: Run tests to verify failure**
  - Run: `cd apps/app && NO_PROXY=127.0.0.1,localhost no_proxy=127.0.0.1,localhost flutter test --no-pub test/data/ test/state/`
  - Expected: FAIL.

- [ ] **Step 3: Implement `lib/data/*` and `lib/state/*` using parallel subagents**
  - Agent A: `backend_gateway.dart`, `firebase_native_gateway.dart`, `firebase_rest_gateway.dart`
  - Agent B: `local_store.dart` (with JSON import/export + CSV export + migration helper from legacy v2 snapshot keys)
  - Agent C: `auth_controller.dart`, `ledger_controller.dart`, `people_controller.dart`, `app_scope.dart`

- [ ] **Step 4: Verify full suite + analyzer + CodeRabbit Review Gate**
  - Run: `cd apps/app && flutter analyze --no-pub && NO_PROXY=127.0.0.1,localhost no_proxy=127.0.0.1,localhost flutter test --no-pub`
  - Expected: `No issues found!` and 100% of existing + new tests pass.
  - Dispatch `code-reviewer` subagent on Task 3 diff; fix any high/critical findings.

---

## Handoff to UI Plan (Tasks 4–7)

Once Tasks 1–3 pass tests & CodeRabbit review (and you share your visual reference photo/video), we will write the concise **Phase 2 UI & Release Plan (Tasks 4–7)** covering:
- **Task 4:** New visual design system (`core/theme.dart`) + simplified 4-tab navigation (`Home`, `People`, `+`, `Plan`, `Insights & Me`) + Auth/Onboarding refresh
- **Task 5:** Concise refactors of Home, Quick Add, and Plan (Budgets + Packages)
- **Task 6:** Dedicated **People** screen (`1-on-1 Tabs` + `Splitwise Groups` with live multi-user streams & 1-tap invite links)
- **Task 7:** Refactored Insights/Profile/AI Copilot, removal of legacy `supabase_service.dart` & `ledger_notifier.dart`, free `version.json` update checker, APK + Vercel `/app/` deploy, and final CodeRabbit audit.
