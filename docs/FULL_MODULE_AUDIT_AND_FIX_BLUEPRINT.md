# LonyoGang Heritage — Full Module Review, Cloud API Parity & Brand Color Implementation Blueprint

> **Scope:** End-to-end engineering review of every module across the Flutter mobile client (`lib/`), Android native resources (`android/`), and Node/TypeScript/PostgreSQL cloud backend (`backend/`).  
> **Deployment Constraint:** **Zero Docker** — all backend services, tests, and cloud deployment plans use native Node.js 22, managed PostgreSQL, S3/R2 object storage, and native process/cron runners.

---

## 1. Executive Summary & Priority Overview

LonyoGang Heritage already has a strong cryptographic and architectural foundation (local-first E2EE AES-256-GCM vault, Ed25519 JWTs, Argon2id, Fastify + Zod backend, itemized multi-item expenses, spatial OCR, institutional PDF reports, and PIN/biometric App Lock). However, this full-system audit identified **four critical systemic gaps** that must be resolved before production cloud launch:

1. **Brand Color Disconnect (Logo vs. UI Screens):** The Granary logo defines **Heritage Navy (`#102D3F`)**, **Heritage Gold (`#B58A3A`)**, and **Institutional Sage (`#62816B`)**, yet **16 of 22 UI presentation files have zero uses of `LG.gold`**, `LG.sageSoft` and `LG.goldSoft` were flattened to `#F1F4F2` (causing unreadable white-on-near-white switches and invisible warning highlights), `PrimaryCTA` regressed its gold arrow, Bottom Navigation lost its Gold active/Add accent, and the Android launch splash is still the default unbranded white/black Flutter template.
2. **Cloud Sync Silent-Drop & Key-Bootstrap Bugs (Mobile):** In default installs (`LockMode.none`), cloud sync silently drops **100% of writes**; `ResourceHydrator` skips every record authored on the same device while counting them as applied; incremental sync advances its cursor past locked-vault events (permanently losing them); and `/sync/envelope` is not exchanged automatically on sign-in or passphrase change.
3. **Breaking Mobile ↔ Backend API Contract Bugs (P0):**
   - `npm run migrate` crashes on every fresh database (`schema_migrations` created twice in `migrate.ts` + `0001_initial.sql`).
   - `POST /recovery/redeem` returns `{serverShare}`, while Flutter parses `decoded['wrapKey']` (guaranteed runtime `TypeError` crash), and `enrollRecovery` discards `wrapKey` and `deviceShare`.
   - `POST /bank/pending-imports/:id/imported` causes a guaranteed HTTP `500` PostgreSQL FK violation because `bank_transactions.imported_event` references `events(id)` while mobile passes `LedgerEvent.id`.
4. **Backend Cloud Production Hardening & Mobile Module Gaps:** `@fastify/rate-limit` runs before `requireAuth` (causing carrier CGNAT users in Uganda to collide on IP buckets), `TRUST_PROXY="false"` mis-parses as truthy string, `/healthz/ready` leaks internal errors if `OPS_SHARED_SECRET` is unset, attachment commits buffer 25 MB in RAM, and several mobile modules have concrete bugs (multi-currency assets displaying as `UGX` on Portfolio/Details, stale data on `AssetPerformanceScreen`, missing `Expenses`/`Documents` chips on Search, double-lock friction between PIN and vault passphrase).

---

## 2. Part A — Brand Color System & Logo Alignment Across All UI Screens

### 2.1 Root-Cause Diagnosis: Why Logo Colors Are Missing on Screens

| Surface / File | Current State | Defect / Root Cause |
|---|---|---|
| **Logo (`GranaryEmblem` & `BrandMark`)** (`lib/presentation/widgets.dart:19-190`) | Roof/finial/plinth = `LG.gold` (`#B58A3A`); Body/pillars = `LG.navy` (`#102D3F`) | Correctly branded — serves as the canonical brand anchor. |
| **Theme tokens** (`lib/core/design.dart:25-26`) | `LG.sageSoft = surfaceSubtle` (`#F1F4F2`), `LG.goldSoft = surfaceSubtle` (`#F1F4F2`) | Flattening soft brand tints to neutral grey broke active switches (`ScheduledContributionsScreen`, `NotificationPreferencesScreen`: white thumb on `#F1F4F2` track) and neutralized `RENEW SOON` on `DocumentsScreen` (`#F1F4F2` on `#102D3F` looks identical to white). |
| **Component Themes** (`lib/core/design.dart:252-414`) | `navigationBarTheme`, `floatingActionButtonTheme`, `switchTheme`, `checkboxTheme`, `progressIndicatorTheme`, `inputDecorationTheme`, `textButtonTheme` | All hardcoded to `LG.navy` / `Color(0x14102D3F)` — completely ignoring `ColorScheme.secondary` (`LG.sage`) and `ColorScheme.tertiary` (`LG.gold`). |
| **`PrimaryCTA`** (`lib/presentation/components.dart:161-215`) | Trailing arrow uses `LG.onDarkMuted` | Direct regression against its own docstring (*"discreet gold trailing arrow"*). |
| **Bottom Navigation + Center Add** (`lib/presentation/app.dart:36-47`) | Plain navy indicator + outline `+` icon | Drops the signature Heritage Gold (`#B58A3A`) active destination & elevated Gold `+` action button from Theme 1. |
| **16 of 22 Presentation Files** | **0 uses of `LG.gold`** (including all 2,224 lines of `expenses_screen.dart` and all 1,017 lines of `app_lock_screen.dart`) | Screens look flat monochrome navy instead of cohesive LonyoGang Heritage navy + gold + sage. |
| **Android Native Splash** (`android/app/src/main/res/drawable/launch_background.xml`, `values-night/styles.xml`) | Default Flutter `@android:color/white` and `Theme.Black.NoTitleBar` | Unbranded flash (raw black on dark-mode devices) before Flutter loads. |
| **Unused Brand PNGs** (`pubspec.yaml:55-56`) | `assets/brand/theme1-primary.png` & `theme1-granary.png` | Byte-identical 512×512 duplicates never referenced in `lib/`. |
| **PDF Reports** (`lib/data/report_generator.dart:44-51`) | `_gold` used only inside vector emblem; `_sage` & `_positive` absent | Body headers/dividers/positive metrics miss brand cohesion. |

### 2.2 Institutional Brand Color Role Specification

| Token | Hex | Contrast Role & Exact Application |
|---|---|---|
| `LG.navy` | `#102D3F` | **Primary Authority (60%):** Dark statement hero cards (`_NetWorthHero`, Portfolio/Expenses/Debts/Documents/Reports banners), primary buttons, AppBar/page headings (`LG.ink`), structural icons. |
| `LG.gold` | `#B58A3A` | **Brand Signature Accent (~10%):** Bottom `NavigationBar` active icon/label & center `+` Add button fill (white `+`), `PrimaryCTA` trailing arrow on navy, `StepProgress` active bar, active OTP/PIN highlight, subtle `2px` gold accent rule on dark navy hero cards and PDF mastheads. |
| `LG.goldDeep` *(NEW)* | `#8F6A26` | **Accessible Gold Text on Light Surfaces (4.7:1 AA on white):** Secondary accent links (`Sign in`, `View all`, `View reports`, `Add item`) and warm warning text. |
| `LG.goldLight` *(NEW)* | `#D8B064` | **Accessible Gold on Dark Navy (>7:1 AAA on `#102D3F`):** High-priority dark-hero callouts (`DocumentsScreen` `RENEW SOON` metric, hero trend highlights). |
| `LG.goldSoft` *(FIX)* | `#F7F2E6` | **Warm Gold Tint Surface (replaces `#F1F4F2`):** Subtle warm wash for renew-soon / stale-valuation alerts, milestone badges, and active nav indicator (with `#E4D3AF` hairline border). |
| `LG.sage` | `#62816B` | **Stewardship & Security (~15%):** Active `Switch` track (with `LG.white` thumb), `Checkbox` active fill, `ProgressIndicator` active bar for wealth goals & allocation progress, security/encryption/privacy shields (`SecurityNotice`, `PrivacyBanner`, `AppLockSettingsScreen`, `TransparencyScreen`). |
| `LG.sageSoft` *(FIX)* | `#EDF3EF` | **Soft Sage Tint Surface (replaces `#F1F4F2`):** `SecurityNotice` & `PrivacyBanner` wash, `Sparkline` area fill, `MoreScreen` avatar wash, verified `StatusChip` background. |
| `LG.positive` / `LG.negative` / `LG.negativeSoft` *(NEW)* | `#2E6F4E` / `#AB4E46` / `#FAF0EF` | **Financial Semantics:** Positive returns & inflows (`+`) in `LG.positive`; outflows/expenses/debts/overdue alerts in `LG.negative` with optional `LG.negativeSoft` well. |

### 2.3 Exact File-by-File Brand Color Fix Plan

1. **`lib/core/design.dart`:** Add `goldDeep`, `goldLight`, `negativeSoft`, `goldLine`, `sageLine`; restore `sageSoft = Color(0xFFEDF3EF)` and `goldSoft = Color(0xFFF7F2E6)`; update `navigationBarTheme`, `switchTheme` (`LG.sage`), `checkboxTheme` (`LG.sage`), `progressIndicatorTheme` (`LG.sage`), `inputDecorationTheme` (focused border `LG.gold`), and `textButtonTheme` (`LG.goldDeep`).
2. **`lib/presentation/app.dart:36-47`:** Style the center `+` Add navigation destination as a rounded `LG.gold` pill with white `+` icon.
3. **`lib/presentation/components.dart` & `lib/presentation/widgets.dart`:** Fix `PrimaryCTA` trailing arrow (`LG.gold`); apply `LG.sageSoft` + `LG.sage` to `SecurityNotice` & `PrivacyBanner`; wire semantic tints to `StatusChip`; give `AssetTile` class icons restrained brand tones (`navy`/`goldDeep`/`sage`/`muted`).
4. **Hero Cards (`screens.dart`, `expenses_screen.dart`, `legacy_screens.dart`, `detail_screens.dart`):** Add a refined `2px` `LG.gold` accent hairline inside dark-navy hero cards; fix `DocumentsScreen` `RENEW SOON` (`LG.goldLight`); color positive/negative returns & inflows/outflows with `LG.positive`/`LG.negative`.
5. **Broken Switch Overrides & Monochrome Screens:** Remove `activeTrackColor: LG.sageSoft` overrides in `analysis_screens.dart:434` and `legacy_screens.dart:1040-1050`; apply `LG.gold` PIN/step indicators and `LG.sage` security badges in `app_lock_screen.dart`.
6. **Android Native Launch Splash:** Update `drawable/launch_background.xml`, `drawable-v21/launch_background.xml`, and `values-night/styles.xml` to `#102D3F` with centered `@mipmap/ic_launcher_foreground`; remove unused duplicate `assets/brand/theme1-*.png` from `pubspec.yaml`.
7. **PDF Reports (`lib/data/report_generator.dart`):** Add `_sage` & `_positive`, a `1.5pt` `_gold` masthead rule, and positive metric coloring.

---

## 3. Part B — Cloud API Services & Mobile-to-Cloud Sync Blueprint

### 3.1 Mobile ↔ Backend Contract Audit (All 56 Endpoints)

| Sev | Area / Endpoint | Exact Defect | Concrete Fix |
|---|---|---|---|
| **P0** | **`npm run migrate`** (`backend/src/scripts/migrate.ts:42` + `0001_initial.sql:191`) | Crashes on every fresh Postgres DB (`relation "schema_migrations" already exists`). | Change `0001_initial.sql:191` to `create table if not exists schema_migrations (` and add CI test running `npm run migrate` on a clean DB. |
| **P0** | **`POST /recovery/enroll` & `/recovery/redeem`** (`recovery.ts:62-97`, `remote_sync.dart:674-710`, `security_screens.dart:209`) | Server returns `{serverShare}`; mobile reads `decoded['wrapKey']` → guaranteed `TypeError`. `enrollRecovery` discards `wrapKey` & `deviceShare`. `routes/misc.ts:144` makes `password` optional on enroll. | Require `password` on enroll; persist `deviceShare` in secure storage; wrap `contentKey` with `wrapKey`; implement GF(256) Shamir combine on mobile to reconstruct `wrapKey` from `printableShare + serverShare` and unlock/reset passphrase without losing vault data. |
| **P0** | **`POST /bank/pending-imports/:id/imported`** (`0001_initial.sql:155`, `bank_providers_screen.dart:194-210`) | Guaranteed HTTP `500` FK violation (`imported_event` references `events(id)`, while mobile sends `LedgerEvent.id` before sync). | Migration `0007_fixes.sql`: drop FK constraint on `bank_transactions.imported_event`; add `POST /bank/pending-imports/:id/dismiss`; make approval idempotent. |
| **P0** | **`ResourceHydrator` drops own-device records** (`sync_reducer.dart:37`, `resource_hydrator.dart:84-99`) | `SyncReducer.apply` skips `record.deviceId == store.deviceId` and returns `true`, silently dropping all same-device records after reset/rehydrate. | Add `bool ignoreDeviceEcho = false` to `SyncReducer.apply`, pass `true` from `ResourceHydrator.hydrate()`, and rotate `deviceId` on `resetLocal()`. |
| **P0** | **Sync cursor skips locked-vault events** (`remote_sync.dart:292-304`, `main.dart:196-203`) | Periodic/resume sync advances & persists cursor past events that returned `false` while vault was locked. | Gate `remote.sync()` on `vault.isUnlocked && vault.activeKey != null`; halt cursor advancement at first `false` return in `_pullEvents`. |
| **P0** | **Default install (`LockMode.none`) never syncs** (`portfolio_store.dart:129-133`) | `_recordOutbox` returns early when `vault.activeKey == null`; signed-in users without passphrase sync zero writes. | Provision/require vault sync passphrase during online sign-in/sign-up, upload `/sync/envelope`, and run `backfillAllRecordsToOutbox()` to enqueue pre-existing local records. |
| **P0** | **Cross-device `/sync/envelope` not bootstrapped/rotated** (`main.dart:319-353`, `security_screens.dart:301-345`) | `onSignInSuccess` hydrates without fetching/importing or uploading `/sync/envelope`; passphrase change never re-uploads envelope. | Fetch/import or upload `/sync/envelope` before hydration in `onSignInSuccess`; re-upload envelope in `_changePassphrase`. |
| **P1** | **Production API URL, path stripping & URL encoding** (`main.dart:38-41`, `remote_sync.dart:278,783,815`, `attachment_syncer.dart`, `fx_remote.dart`) | Empty default `LONYOGANG_BACKEND_URL`; `_baseUri.resolve('/...')` strips path prefixes; unencoded `$id` in `/resources/$kind/$id`; missing HTTPS checks on `AttachmentSyncer` & `FxRemoteClient`; release cleartext loopback in `network_security_config.xml`. | Supply production URL via `--dart-define`; fix prefix-preserving URL builder; `Uri.encodeComponent` all path params; enforce HTTPS across all 3 clients; move cleartext loopback into `<debug-overrides>`. |
| **P1** | **Sign-out & idle logout leak sessions/outbox** (`online_privacy_screen.dart:118-138`, `main.dart:173-194`) | Sign-out never revokes server session or clears `SyncOutbox`; idle logout leaves `RemoteSyncService` status stale; failed 401 refresh never clears tokens. | Store `sessionId`, call `DELETE /identity/sessions/:id`, clear `SyncOutbox` on sign-out/switch, call `wipeLocalCredentials()` on idle logout & terminal refresh failure. |
| **P1** | **Sync completeness bugs** (`portfolio_store.dart:305-335`, `sync_reducer.dart:335-346`, `resource_hydrator.dart:123-199`) | `upsertAsset` doesn't emit `valuation`; `_replaceBeneficiaries` throws on 100% share swap; reversal ordering drops; missing `alert_dismissal`/`valuation`/`target_weights`/`notification_options` tombstone handlers; `ownerName` unsynced. | Emit `valuation` in `upsertAsset`; add atomic `replaceBeneficiaries`; two-pass reversal hydration; handle all 15 kinds in `_applyDeletion`; sync `ownerName`. |
| **P1** | **Attachment cloud sync bugs** (`sync_reducer.dart:273-301`, `portfolio_store.dart:205-251,828-900`, `attachment_syncer.dart:124-127`) | Failed downloads save broken paths & never retry; `retryPendingAttachments` runs signed-out with no mutex; passphrase enable re-encrypts locally without clearing old weak-key `serverId`; `deleteRemote` ignores HTTP status. | Check `File.existsSync()` + add download retry & on-demand download; add auth guard + mutex on `retryPendingAttachments`; clear `serverId` on key change; validate `deleteRemote` response. |
| **P1** | **FX signature, stale micros & provider URL** (`fx.ts:138-285`, `fx_remote.dart:20-55`) | Deprecated `exchangerate.host` URL; `staleFallback` omits `ugx_per_unit_micros`; mobile ignores Ed25519 signature & re-syncs public quotes into user outbox. | Update provider endpoint; preserve `ugx_per_unit_micros` on fallback; verify Ed25519 signature in `FxRemoteClient`; avoid echoing server FX quotes into user outbox. |
| **P2** | **Unwired cloud endpoints** | Passkeys (6 routes), Push tokens (2 routes), Billing checkout (missing on backend), Audit `findById` (missing route). | Add Flutterwave/Stripe checkout & portal routes + mobile upgrade CTA; wire FCM/APNs push token registration + reminder scheduler; wire native passkeys or hide disabled stub button. |

### 3.2 Backend Cloud Hardening (Zero Docker)

1. **`@fastify/rate-limit` `preHandler` bug (`server.ts:231-243`):** Move authenticated rate-limiting to `preHandler` (after `requireAuth`) so `accountId` is keyed instead of carrier CGNAT IP; add Redis store for multi-instance scale.
2. **Env & Boot Guards (`config.ts:34`, `index.ts:8-10`, `.env.example`):** Parse `TRUST_PROXY` explicitly (`true`/`false`/hop count); fix `.env.example` (`TRANSPARENCY_NOTARY=opentimestamps`, `MOMO_TARGET_ENV=mtnuganda`); enforce prod boot guards for `OPS_SHARED_SECRET`, `TRANSPARENCY_NOTARY`, `FX_PROVIDER`, `PASSWORD_PEPPER`, `DB_SSL`; attach `pool.on('error')` in `db.ts`.
3. **Health & Observability (`server.ts:197-214, 276-334`):** Return `503` on `/healthz/ready` when `OPS_SHARED_SECRET` is unset or KMS/S3 degraded; cache KMS probe 60s; redact `*.code`, `*.token`, `*.printableShare`, `*.serverShare`, `*.wrapKey`, `*.providerToken`, `x-ops-token`, and webhook signatures in Pino; delete dead `backend/src/logger.ts`.
4. **Auth & Sync Hardening (`identity.ts`, `sync.ts`, `resources.ts`, `0007_fixes.sql`):** Transactional `FOR UPDATE` refresh rotation + reuse revocation + absolute session cap; TOTP `last_totp_step` replay guard; don't require phone verification when SMS is unconfigured; composite PK `(account_id, id)` on `events`; index-friendly pagination (remove `date_trunc` mismatch); unconditional `validateIntegrityAssertion` on `/resources`; per-event size limit on `/sync/events`; per-route limit on `/audit/anchors/run`.
5. **Streaming Attachments & Housekeeping Cron (`attachments.ts`, `src/scripts/housekeeping.ts`):** Stream S3 `GetObject` through `crypto.createHash('sha256')` (eliminates 25 MB RAM buffer); lock quota check in transaction; schedule hourly `housekeeping.ts` (uncommitted S3 blobs, expired challenges/OTPs/sessions, inactive push tokens) + weekly `anchor.ts` via native OS/platform cron.

### 3.3 Native Cloud Deployment (No Docker)

- **Postgres:** Managed PostgreSQL 16 (Neon / Supabase / RDS / Render) with `DB_SSL=true`, PITR, and pre-deploy `npm run migrate`.
- **Blob Storage:** Cloudflare R2 or AWS S3 with `S3_ENDPOINT`/`S3_BUCKET` and least-privilege credentials.
- **Compute:** Node.js 22 native service (Render, Railway, Fly buildpack, or Ubuntu VPS + `systemd` + Caddy/Nginx TLS) + `KMS_PROVIDER=aws`.
- **Cron:** Native hourly `node dist/scripts/housekeeping.js` + weekly `node dist/scripts/anchor.js`.
- **Mobile Release:** Build with `--dart-define=LONYOGANG_BACKEND_URL=https://api.lonyogang.com --split-per-abi --obfuscate`.

---

## 4. Part C — Module-by-Module Mobile Client Gap Matrix (All 15 Modules)

1. **Home (`screens.dart:25-462`):** Make `Gross assets`/`Liabilities` KPIs and `SyncOutboxBadge` tappable; sort `Your assets` by FX-converted value desc; add trend link on hero.
2. **Portfolio & Assets (`screens.dart:465-1115`, `wealth_screens.dart:103-130`, `finance.dart`):** Apply `convertToUgx` in `PortfolioScreen`, `InvestmentOverviewScreen`, `propertyEquity`, `allocationDrift`, `assetReturns`, `wealthHistory`; display native currency via `LG.moneyIn`; replace raw `status.name` with `recordStatusChip`; fix partial-ownership deposit math; scope property income drilldown & add `"View all"` linked events.
3. **Liabilities (`screens.dart:1117-1186`, `detail_screens.dart:172-296`, `forms.dart:571-938`):** Dynamic currency labels & `LG.moneyIn`; `asOf` date picker; add `"Record repayment"` & `AttachmentsBlock`; show lender & `dueAt` on list tiles; align hero with `attributableUgx`.
4. **Daily Expenses (`expenses_screen.dart`):** Align period export & hero metric to active `_ExpensePeriod`; add currency selector & persist `currency`; add Archive/Delete menu directly on `ExpenseDetailScreen`.
5. **Transactions (`screens.dart:1302-1437`, `detail_screens.dart:23-166`):** Add `eventKindLabel(EventKind)`; `+`/`−` semantic colors + period filter; tappable `Linked asset` & `Reverses entry`.
6. **Goals (`forms.dart:1221-1445`):** Show funded `%`, add quick `"+ Add progress"` sheet, accept commas/decimals consistently.
7. **Documents (`legacy_screens.dart:31-635`, `detail_screens.dart:298-708`):** Fix `RENEW SOON` (`LG.goldLight`), add empty-state CTA, make `Linked asset` tappable.
8. **Analysis (`analysis_screens.dart`):** Fix stale `asset` bug in `AssetPerformanceScreen:741,750`; fix unreadable `ScheduledContributionsScreen:434` switch; format cadence enum; add `"Skip"` on due schedules; add date labels & `%` change on `HistoricalTrendScreen`.
9. **Reports, Search & Archived (`report_generator.dart`, `wealth_screens.dart:52-469`):** Add `Expenses` & `Documents` chips on `PortfolioSearchScreen` + open `ExpenseDetailScreen`; add spacing & permanent delete in `ArchivedRecordsScreen`; guard CSV formula injection (`=`, `+`, `-`, `@`); cache `_PdfFonts`; format foreign currency properly.
10. **Legacy, Alerts & Reminders (`legacy_screens.dart:637-1069`, `notifications.dart`, `forms.dart:1447-1840`):** Fix unreadable `NotificationPreferencesScreen` switches; add `scheduledContributions` toggle; debounce `syncWith()`; wire `onNotificationTap` deep-link; add `"Dismiss"` on `NotificationDetailScreen`; fix local timezone detection.
11. **Onboarding & Auth (`onboarding_screens.dart`, `online_account_screen.dart`):** Unify duplicate auth UIs; persist `PortfolioSetupScreen` `picks` & wire `enableBiometric`; support email+phone OTP; remove fake phone recovery & preview-mode disclaimers in online mode; add missing `mounted` guards.
12. **Security, App Lock & Crypto (`app_lock.dart`, `app_lock_screen.dart`, `crypto.dart`, `secure_storage.dart`):** Persist failed-attempt lockout in `OsSecureKvStore`; add app-switcher privacy overlay + Android `FLAG_SECURE`; unify single-unlock flow when PIN + vault passphrase are both enabled; offload 120k PBKDF2 to `Isolate.run`; fail closed on release secure-storage errors.
13. **Online Privacy, TOTP, Sessions & Audit (`online_privacy_screen.dart`, `totp_enrol_screen.dart`, `sessions_screen.dart`, `transparency_screen.dart`):** Export DSAR as `.json` file via share sheet; render QR code + password rotation prompt in `TotpEnrolScreen`; highlight current device in `SessionsScreen`; verify Merkle chain locally in `TransparencyScreen`; guard signed-out states cleanly.
14. **Bank & Billing (`bank_providers_screen.dart`, `legacy_screens.dart:1224-1404`):** Persistent import dismiss, account/category picker on approve, sign-in guard, real OAuth/checkout when credentials provisioned.
15. **Settings (`forms.dart:1842-1919`):** Add `"Archived records"` row referenced across Expense/Liability/Document archive dialogs.

---

## 5. Part D — Phased Implementation Roadmap

- **Phase 1 — Brand Color & Logo Unification:** `design.dart`, `app.dart`, `components.dart`, `widgets.dart`, all monochrome screens & hero cards, Android native splash, PDF `_gold`/`_sage`.
- **Phase 2 — P0 Cloud Sync & Contract Fixes:** `0001_initial.sql` migration fix, Shamir recovery end-to-end, Bank import FK fix, `ResourceHydrator` `ignoreDeviceEcho`, sync cursor lock-gate, `LockMode.none` sync bootstrap + backfill, automatic `/sync/envelope` exchange, `upsertAsset` valuation sync, atomic beneficiaries, sign-out revocation & outbox clear, attachment retry/mutex.
- **Phase 3 — Backend Cloud Production Hardening (Zero Docker):** Rate-limit `preHandler`, `TRUST_PROXY`, `pool.on('error')`, `/healthz/ready` auth & boot guards, refresh token rotation + TOTP replay guard, `events` composite PK & indexes, streaming attachment SHA-256, `housekeeping.ts` cron, Pino log redaction, FX provider & signature verification.
- **Phase 4 — Mobile Module & Security Polish:** Multi-currency FX fixes, `AssetPerformanceScreen`, `PortfolioSearchScreen`, `ExpenseForm`/`Detail`, `LiabilityDetail`, persistent AppLock cooldown + `FLAG_SECURE` + single-unlock + isolate PBKDF2, TOTP QR, DSAR file export, unified auth, `Settings → Archived records`, CSV formula guard.
- **Phase 5 — Native Cloud Deploy & Compressed APK Release:** Deploy to managed Postgres + R2/S3 + Node 22 + cron, build compressed split APKs with `--dart-define=LONYOGANG_BACKEND_URL=...`, verify two-device E2E sync, publish GitHub release.
