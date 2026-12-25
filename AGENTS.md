# Saldo° Workspace & UI Architecture Guidelines

## Core Principle: Less Clutter, Clear Navigation, Everything Editable

1. **No Cramped Single-Page Dumping**
   - Give every workflow its own proper route, page, or focused bottom sheet instead of squeezing unrelated widgets onto one screen.
   - Use plain English labels (`Transactions`, `Budgets`, `Splits`, `Profile`, `Settings`) — avoid internal engineering jargon (`RLS`, `RPC`, `Solo-First Obligations`).

2. **Color & Surface Tokens (`docs/DESIGN.md`)**
   - Canvas: Warm Hardware Stone `#F3F2EE`
   - Surface / Cards: Paper White `#FFFFFF` with `1px` `#DFDDD6` borders
   - Primary Accent & Anchor Cards: Deep Obsidian `#141414` (never `#000000`), Signal Emerald `#22C55E` (`#147236` on light surfaces for WCAG 4.5:1 contrast)
   - Friend Splits / Debts Highlight: Warm Gold `#C9A24B` (`#8A691E` ink)
   - Warnings / Delete / Sign Out: Alert Coral `#F04438` (`#C62828` ink)

3. **Navigation & Screen Responsibilities**
   - **Auth Flow (Dedicated Separate Pages):**
     - **Login Page:** Clean compact layout with **`Continue with Google`** prioritized at top, a subtle **`Last used`** badge on the most recent login method (`Google`, `Password`, `Magic Link`), an Email input switching cleanly between **Password** and **Magic Link / 6-digit Code**, a clear link to **Sign Up**, and a subtle Demo option.
     - **Sign-Up Page (Separate Screen):** Priority **`Continue with Google`**, Name, Email, Password, optional Starting Cash balance (`Rs 0` default for real accounts), and 6-digit email verification support.
   - **Main 3-Tab Shell + Circular `+` Add Button:**
     - **Tab 1 — Transactions (Home):** Bold greeting + user handle, clickable avatar (opens Profile / Settings), clean Obsidian Balance Card, 3 quick-action pills (**`Split`**, **`Scan`**, **`Transfer`**), horizontal **Account filter + `+ Account`** bar, collapsible Search & Date filters (`All`, `Today`, `Week`, `Month`), and a date-grouped transaction list (`Today`, `Yesterday`, dates). Remove radial dials and sync status widgets from Home.
     - **Tab 2 — Budgets & Stats:** Compact monthly total + editable monthly & per-category budgets, **`+ Category`** creator, and the **7-day Dot-Matrix Velocity Chart** kept exclusively here.
     - **Tab 3 — Splits:** Plain-English debt summary (`Owed to you`, `You owe`, `Net`) + horizontal 16-dot meter, friend rows with one-tap **`Settle`**, **`Edit`**, and **`+ Split / Loan`**.
   - **Global `+` Add / Edit Sheet:**
     - Top inline **`AI / Scan Receipt`** quick-fill pill (`Type "350 coffee with Ali"` or `Scan`).
     - Fast numeric amount input with an optional **`Calc`** toggle for `+ − × ÷ =` math operators only when tapped.
     - 1-tap Category chips, Account selector, Note input, optional Split toggle, **`Save`**, and **`Delete`** when editing.
   - **Dedicated Secondary Pages (Proper Sub-Navigation):**
     - **Profile Page:** Edit display name, inspect email & active login method, Sign Out.
     - **Settings Page:** Currency picker (`PKR`, `USD`, `EUR`), Accounts manager, Export CSV, Clear Demo/Local Data, App version.

4. **Everything Is Editable**
   - **Transactions:** Tapping any transaction row (Recent Ledger or filtered list) opens it for editing (type, amount, category, account, note, date) or deletion.
   - **Accounts:** Add, rename, or adjust Cash/Bank/Card accounts cleanly.
   - **Budgets & Categories:** Tap any budget bar to adjust its limit or rename; add custom categories.
   - **Splits:** Edit amounts, settle in one tap, or delete settled/mistaken entries.
   - In Supabase sync mode, transaction reversals use `public.reverse_transaction_atomic(uuid)` so `balance_entries` immutability is never violated.
