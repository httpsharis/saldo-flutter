# Saldo — Multi-Platform Personal Finance & Shared Ledger

Lean monorepo housing the cross-platform **Flutter** app (Android, iOS, Web, Windows, macOS, Linux), the animated **Astro** marketing site, and the **Supabase** ledger backend.

## Structure

```text
Saldo/
├── apps/
│   ├── app/        # Flutter 3.47+ (Riverpod, go_router, Supabase Auth, Warm Paper Ledger UI)
│   └── site/       # Astro + Tailwind CSS animated marketing site & release download hub
├── supabase/       # Postgres migrations (append-only balance_entries + RLS) & Edge Functions
├── docs/           # Architecture & design specifications
└── .github/workflows/
    ├── ci.yml          # Flutter analyze/test + Astro build check
    ├── release-all.yml # 6-platform release matrix -> GitHub Releases
    └── deploy-site.yml # Astro marketing site + Flutter Web deployment
```

## Quick Start

### Flutter App (`apps/app`)
```bash
cd apps/app
cp .env.example.json .env.json
flutter pub get
flutter test
flutter run --dart-define-from-file=.env.json
```

### Marketing Site (`apps/site`)
```bash
cd apps/site
npm install
npm run dev
```
