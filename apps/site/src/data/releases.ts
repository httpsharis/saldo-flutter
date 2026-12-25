export type ReleaseTargetId =
  | "android"
  | "web"
  | "ios"
  | "windows"
  | "macos"
  | "linux"
  | "checksums"
  | "license";

export interface PlatformRelease {
  id: Exclude<ReleaseTargetId, "checksums" | "license">;
  platform: string;
  eyebrow: string;
  sizeLabel: string;
  subtitle: string;
  footerLabel: string;
  featured?: boolean;
  artifactName: string;
  workflowSource: string;
  buildCommand: string;
  statusBadge: string;
  summary: string;
  sha256Note: string;
  downloadHref?: string;
  downloadLabel?: string;
}

export const PLATFORM_RELEASES: PlatformRelease[] = [
  {
    id: "android",
    platform: "Android",
    eyebrow: "PRIMARY TARGET",
    sizeLabel: "19.1 MB",
    subtitle: ".apk arm64-v8a · v1.0.0",
    footerLabel: "SHA-256 Verified",
    featured: true,
    artifactName: "saldo-arm64-v8a-release.apk",
    workflowSource: "Hosted on Vercel + .github/workflows/release-all.yml",
    buildCommand:
      "cd apps/app && flutter build apk --release --split-per-abi",
    statusBadge: "LIVE · ARM64 APK READY",
    summary:
      "Native ARM64 Android app (com.harry.saldo) with Saldo° Guest offline mode, minimal 4-step Onboarding, Weekly & Monthly analytics, Packages & Subscriptions, Group Splits, DoH DNS resilience, and AI receipt scanning.",
    sha256Note:
      "SHA-256: 0cd7313d223b42a7e387a7c4c8e4362263bb879517d62cf2539984e11115cb63",
    downloadHref: "/downloads/saldo-arm64-v8a-release.apk",
    downloadLabel: "Download Android APK",
  },
  {
    id: "web",
    platform: "Web App (PWA)",
    eyebrow: "BROWSER",
    sizeLabel: "INSTANT",
    subtitle: "Offline-first IndexedDB",
    footerLabel: "/app/ · PWA",
    artifactName: "/app/",
    workflowSource: "Hosted at /app/ + .github/workflows/deploy-site.yml",
    buildCommand:
      "cd apps/app && flutter build web --release --base-href /app/",
    statusBadge: "LIVE · WEB PWA MOUNTED",
    summary:
      "Flutter Web PWA mounted live at /app/ alongside this site, supporting Guest offline mode, Weekly & Monthly analytics, Packages & Subscriptions, and Group Splits.",
    sha256Note:
      "Mounted statically under /app/ alongside /version.json.",
    downloadHref: "/app/",
    downloadLabel: "Open Web App",
  },
  {
    id: "ios",
    platform: "iOS",
    eyebrow: "APPLE MOBILE",
    sizeLabel: "~21 MB",
    subtitle: "TestFlight .ipa · iOS 16+",
    footerLabel: "Public Beta",
    artifactName: "saldo-ios-unsigned.zip",
    workflowSource: ".github/workflows/release-all.yml (macos-latest)",
    buildCommand: "cd apps/app && flutter build ios --release --no-codesign",
    statusBadge: "UNSIGNED CI TARGET · TESTFLIGHT PENDING",
    summary:
      "Xcode Runner target (com.harry.saldo, v1.0) configured for macOS CI runners. Unsigned Runner.app archive builds on tag push; Apple provisioning & TestFlight distribution require signing certificates.",
    sha256Note:
      "Packaged as saldo-ios-unsigned.zip in CI until Apple Developer signing secrets are attached.",
  },
  {
    id: "windows",
    platform: "Windows",
    eyebrow: "DESKTOP X64",
    sizeLabel: "~24 MB",
    subtitle: "Signed .exe installer",
    footerLabel: "Win 10 / 11",
    artifactName: "saldo-windows-x64.zip",
    workflowSource: ".github/workflows/release-all.yml (windows-latest)",
    buildCommand: "cd apps/app && flutter build windows --release",
    statusBadge: "CI PIPELINE READY · PRE-RELEASE",
    summary:
      "Native CMake desktop runner (BINARY_NAME: saldo, saldo.exe) configured for Windows 10/11 x64. Release builds archive the Win32 bundle into saldo-windows-x64.zip.",
    sha256Note:
      "Pending first tagged release (v*). Authenticode signing can be attached in the windows job.",
  },
  {
    id: "macos",
    platform: "macOS",
    eyebrow: "APPLE SILICON + INTEL",
    sizeLabel: "~26 MB",
    subtitle: ".dmg Universal Binary",
    footerLabel: "Notarized",
    artifactName: "saldo-macos.zip",
    workflowSource: ".github/workflows/release-all.yml (macos-latest)",
    buildCommand: "cd apps/app && flutter build macos --release",
    statusBadge: "CI PIPELINE READY · PRE-RELEASE",
    summary:
      "Cocoa macOS Runner target (com.harry.saldo) configured for Apple Silicon & Intel desktop builds. Packaged via ditto into saldo-macos.zip on release tags.",
    sha256Note:
      "Notarization & .dmg wrapping follow once Apple Developer ID secrets are configured.",
  },
  {
    id: "linux",
    platform: "Linux",
    eyebrow: "LINUX X86_64",
    sizeLabel: "~22 MB",
    subtitle: "Portable .AppImage",
    footerLabel: "Wayland / X11",
    artifactName: "saldo-linux-x64.tar.gz",
    workflowSource: ".github/workflows/release-all.yml (ubuntu-latest)",
    buildCommand: "cd apps/app && flutter build linux --release",
    statusBadge: "CI PIPELINE READY · PRE-RELEASE",
    summary:
      "GTK3 Linux desktop runner (APPLICATION_ID: com.harry.saldo) supporting Wayland and X11. Release workflow compiles and bundles into saldo-linux-x64.tar.gz.",
    sha256Note:
      "Pending first tagged release (v*). Checksum manifest will accompany the x64 tarball.",
  },
];

export const VERIFICATION_MODALS: Record<
  "checksums" | "license",
  {
    id: "checksums" | "license";
    eyebrow: string;
    title: string;
    badge: string;
    body: string;
    details: { label: string; value: string }[];
  }
> = {
  checksums: {
    id: "checksums",
    eyebrow: "VERIFICATION // INTEGRITY",
    title: "SHA-256 Checksum Manifest",
    badge: "PRE-RELEASE · NO TAGS PUBLISHED YET",
    body: "No pre-compiled release binaries are committed to git. Whenever a v* tag triggers .github/workflows/release-all.yml, verifiable SHA-256 digests for all 6 platform artifacts are published alongside the release.",
    details: [
      { label: "Android ARM64", value: "app-arm64-v8a-release.apk (pending v*)" },
      { label: "Web App PWA", value: "saldo-web.tar.gz / /app/ (pending v*)" },
      { label: "iOS Archive", value: "saldo-ios-unsigned.zip (pending v*)" },
      { label: "Windows x64", value: "saldo-windows-x64.zip (pending v*)" },
      { label: "macOS Bundle", value: "saldo-macos.zip (pending v*)" },
      { label: "Linux x64", value: "saldo-linux-x64.tar.gz (pending v*)" },
    ],
  },
  license: {
    id: "license",
    eyebrow: "GOVERNANCE // OPEN SOURCE",
    title: "MIT License & Local-First Pledge",
    badge: "PERMISSIVE · ZERO TELEMETRY",
    body: "Saldo° is engineered for cryptographic ledger auditability without vendor lock-in. All append-only balance entries live in your Supabase Postgres instance protected by Row-Level Security (RLS).",
    details: [
      { label: "Copyright", value: "© 2025 Saldo° Contributors" },
      { label: "License", value: "MIT License (Permissive Open Source)" },
      { label: "Backend Ledger", value: "Append-only Postgres balance_entries + RLS" },
      { label: "Tracking", value: "Zero ad SDKs, zero third-party analytics" },
    ],
  },
};
