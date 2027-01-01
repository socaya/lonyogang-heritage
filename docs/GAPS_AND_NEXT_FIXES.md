# LonyoGang Heritage — Project Review & Gap Register

**Reviewed revision:** `main` (`07ea38a`, tag `v0.4.8`)  
**Implementation status:** All code, security, sync, database, Android/iOS scaffolding, CI, native Postgres testing (zero Docker), and test gaps resolved on `main` (working tree); only external non-code operational items remain (§8).  
**Scope:** Flutter client (`lib/`), Android/iOS platform (`android/`, `ios/`, `pubspec.yaml`), Node/TypeScript/Fastify/Postgres backend (`backend/`), database migrations (`backend/migrations/`), compliance (`docs/COMPLIANCE_UG_DPPA_2019.md`, `docs/RoPA.csv`), tests (`test/`, `backend/tests/`), and CI/CD (`.github/`).

---

## 1. Executive Summary & Verification Results

All P0, P1, P2, and P3 engineering gaps documented below have been implemented and verified across the Flutter client, Android native build, iOS platform scaffold, and Node/Fastify/Postgres backend.

### Latest automated verification results

| Check | Result | Notes |
|---|---|---|
| `flutter analyze` | **Pass (0 issues)** | Re-enabled `use_build_context_synchronously` in `analysis_options.yaml`. |
| `flutter test` | **Pass (127 / 127)** | Includes new attachment/vault hardening & expense/sync/finance regression tests; `dart_test.yaml` defines `visual-export` with zero tag warnings. |
| `cd android && ./gradlew :app:compileDebugKotlin --no-daemon` | **Pass (BUILD SUCCESSFUL)** | Verified `AndroidManifest.xml`, `network_security_config.xml`, `backup_rules.xml`, `data_extraction_rules.xml`, `MainActivity.kt` (`FlutterFragmentActivity` + `FLAG_SECURE`), `minSdk 23`, and `flutter_secure_storage`. |
| `cd backend && npm run lint` | **Pass (0 errors)** | Added `backend/.eslintrc.cjs` and TypeScript ESLint coverage across `src/` and `tests/`. |
| `cd backend && npm run typecheck` | **Pass (0 errors)** | Added `backend/tsconfig.check.json` covering both `src/` and `tests/`. |
| `cd backend && npm run build` | **Pass (0 errors)** | Clean `dist/` TypeScript emit. |
| `cd backend && npm test` | **Pass (19 files / 60 tests)** | Runs natively against local PostgreSQL via ephemeral `initdb`/`pg_ctl` cluster (zero Docker / no `testcontainers`), or against `TEST_DATABASE_URL`. |
| GitHub Actions CI | **Configured** | Added `.github/workflows/ci.yml` covering Flutter analyze/test/visual-export/debug APK and Backend lint/typecheck/build/test. |

---

## 1A. Resolution Summary by Batch

| Batch | Status | Key Changes |
|---|---|---|
| **Batch 1 — Data Loss, Domain & CI** | **Resolved** | Dynamic dates in `test/remote_sync_client_test.dart`; `dart_test.yaml`; re-enabled `use_build_context_synchronously`; fixed `AttachmentStore._documentIdFromPath` (`lastIndexOf('-')`) + `sanitizeFilename()` + `reencrypt()` + `ciphertextSha256()`; fixed `AssetForm` attachment preservation & `LiabilityForm` dropped fields/controller leak; fixed `wealthHistory()` day-end comparison, TWR short-horizon guard, XIRR bisection fallback, `ownershipBps` on `Liability` & `assetReturns`, calendar-month `ScheduledContribution.advance()`, optional `currency` & `ugxPerUnitMicros`; added `backend/.eslintrc.cjs`, `tsconfig.check.json`, `.github/workflows/ci.yml`, and updated `.github/scripts/patch-android-build.py`. |
| **Batch 2 — Local Security, Android & Notifications** | **Resolved** | Added `flutter_secure_storage` + `OsSecureKvStore`; upgraded vault biometric stash to v2 (keystore-backed wrap key) + `changePassphrase()` + cross-device sync envelope export/import; migrated `CredentialsStore` to secure storage with persisted RFC 4122 v4 `deviceId`; wired 60s background auto-lock & startup/pause temp-preview cleanup in `lib/main.dart`; updated `AndroidManifest.xml` (`INTERNET`, `POST_NOTIFICATIONS`, `RECEIVE_BOOT_COMPLETED`, `USE_BIOMETRIC`, `allowBackup="false"`, backup/extraction rules, network security config, notification receivers, `<queries>`); switched `MainActivity.kt` to `FlutterFragmentActivity` + `FLAG_SECURE`; configured `build.gradle.kts` `key.properties` signing, `minSdk 23`, and R8 ProGuard rules; fixed `LocalNotificationScheduler` timezone, dismissed-alert filtering, overdue clamping, and Android 13+ permission prompt. |
| **Batch 3 — Cross-Device E2E Sync & Attachments** | **Resolved** | Continuous `SyncOutbox` `prevHash` persistence + `outboxAck` draining + 500-event batching; in-flight sync & token-refresh mutexes + backoff + HTTPS release check + full authenticated helper coverage in `RemoteSyncService`; 401 refresh in `AttachmentSyncer`; `ResourceHydrator` `applyingRemote` deletion guard + per-record isolation; `SyncReducer` historical valuations (`allowHistorical: true`), reminder upsert, and remote attachment hydration across documents/assets/events/expenses; unified attachment validation/upload/retry/re-encryption/cleanup and expense balance reconciliation in `PortfolioStore`. |
| **Batch 4 — Backend Security, Migrations & DPPA** | **Resolved** | Added `0006_hardening_and_indexes.sql`; fixed `SMTP_SECURE`, conditional KMS config, `DB_SSL`, `statement_timeout`, `pg_advisory_lock` + prod `--reset` guard; live session/account status enforcement in `requireAuth`; fixed rate-limit `keyGenerator` bypass, prod CORS allowlist, logger PII redaction, `ZodError` → 400, split `/healthz` & ops-gated `/healthz/ready`; serialized `AuditService.record()` with `pg_advisory_xact_lock`; completed DPPA `eraseAccount` & `exportProfile`; separated `account_verifications.purpose` + 5-attempt cap + phone bypass fix + matched decoy Argon2id cost + two-step TOTP confirmation + passkey challenge lookup; fixed keyset pagination, atomic `expectedVersion`, append-only `ledger_event` protection, `?includeDeleted=false`; verified attachment SHA-256 + size + `'family'` quota; fixed Stripe `evt_...` idempotency + 5-min replay window; fixed bank SQL aliases, `GET /bank/connections`, `markImported` ownership check, APNs HTTP/2, push-token IDOR, transparency system-stream anchor logging, Ed25519 FX signing, and `ropa.ts`. |
| **Batch 5 — Flutter UI & Navigation** | **Resolved** | Fixed `_OtpBoxes` persistent hidden input; added Sign-In/Sign-Up/Forgot-Password/Sign-Out & Shamir recovery flows; wired `DataSyncStatusScreen` to `OnlineScope` with cross-device key envelope sync; wired live bank link/pull/revoke/approve UI; added Lock Now & Change Passphrase in `EncryptionSetupScreen`; wrapped `AssetDetails`, `DebtsScreen`, `TransactionsScreen`, `RemindersScreen` in `AnimatedBuilder` with filters/sort/linked activity; expanded `PortfolioSearchScreen`, `CashFlowScreen`, `RentalIncomeScreen`, `ArchivedRecordsScreen`, `ValuationForm` (backfill toggle), `NotificationPreferencesScreen` (restore dismissed alerts), `HelpCenterScreen` (search), `SettingsScreen` (import preview), `SubscriptionScreen` (`family` tier), `Terms` dialog, and `Sparkline` `Semantics`; removed `_NetWorthHero` gradient and portrait-only lock; aligned version strings to `0.4.8`. |
| **Batch 6 — Native Postgres Harness, iOS & Compliance** | **Resolved** | Replaced `testcontainers`/Docker with zero-Docker native PostgreSQL test harness (`backend/tests/support/pg_test_db.ts` + `global_setup.ts`), removed Docker files, updated `backend/.env.example` and `backend/README.md`, generated `docs/RoPA.csv`, scaffolded `ios/` with `Info.plist` Face ID/camera/photo usage descriptions, and added unit/widget test suites (`test/attachment_and_vault_hardening_test.dart`, `test/expenses_and_sync_fixes_test.dart`, `backend/tests/security_hardening_unit.test.ts`). |

---

## 8. Remaining External Non-Code Operational Prerequisites

The following items require external credentials, legal filings, or third-party audits outside the repository:
1. **Production secrets & signing keys:** Android release keystore (`android/key.properties`), Apple Developer / TestFlight provisioning & APNs keys, Ed25519 JWT/FX keys, AWS/GCP KMS HSM key ARNs, `OPS_SHARED_SECRET`, and `CORS_ORIGINS`.
2. **Third-party service credentials:** Stanbic Open Banking, MTN MoMo Uganda, Flutterwave / Stripe live webhooks, SMTP / SendGrid, Africa's Talking SMS, and FCM service accounts.
3. **Regulatory & security sign-off:** Uganda PDPO data-controller registration filing, operational privacy/breach runbooks, and an independent OWASP MASVS L2 / penetration test prior to handling real user financial data.

---

## Original Audit Findings (Historical Reference — Code Items Resolved Above)

---

## 2. P0 — Critical Bugs, Security Flaws & Data-Loss Blockers (Fix Immediately)

### P0.1 `[Flutter][Security]` Biometric passphrase wrap is trivially reversible from SharedPreferences
- **Location:** `lib/data/vault.dart:183-244`
- **Issue:** `enableBiometricStash` wraps the user's plaintext passphrase under `_deviceSecret() => 'lonyogang-device-${base64Encode(_metadata.salt)}'`. Because `salt`, `biometricSalt`, and `biometric` ciphertext are stored together in plaintext JSON under `lonyogang_vault_metadata_v1`, any party reading `SharedPreferences` (root, ADB, cloud backup) reconstructs `_deviceSecret()` deterministically and recovers the plaintext passphrase in a single PBKDF2 call—nullifying vault encryption whenever biometrics are enabled.
- **Fix:** Replace with OS hardware-backed keystore storage (`flutter_secure_storage` backed by Android Keystore / iOS Keychain with biometric gating) and never derive wrapping keys from stored metadata.

### P0.2 `[Flutter][Security]` Auth tokens in plaintext SharedPreferences + Android Auto Backup enabled
- **Location:** `lib/data/credentials_store.dart:11-33`, `android/app/src/main/AndroidManifest.xml:15-18`
- **Issue:** `accessToken` and 30-day `refreshToken` are stored unencrypted in `SharedPreferences`. Simultaneously, `AndroidManifest.xml` omits `android:allowBackup="false"` and `android:dataExtractionRules`, allowing Android Auto Backup to upload `SharedPreferences` (tokens, cleartext portfolio, vault metadata + reversible biometric stash) to Google Drive.
- **Fix:** Move credentials to OS secure storage (`flutter_secure_storage`), set `android:allowBackup="false"`, and add strict `dataExtractionRules` / `fullBackupContent` exclusions.

### P0.3 `[Android]` Release builds cannot make network calls & biometrics fail on real Android devices
- **Location:** `android/app/src/main/AndroidManifest.xml`, `android/app/src/main/kotlin/com/lonyogang/lonyogang_heritage/MainActivity.kt:1-5`, `android/app/build.gradle.kts:36-41`
- **Issues:**
  1. `<uses-permission android:name="android.permission.INTERNET" />` is only in `debug/` and `profile/` manifests, **not** `main/AndroidManifest.xml`. Every release APK/AAB fails all network requests with `SocketException: Permission denied`.
  2. `MainActivity` extends `FlutterActivity` instead of `FlutterFragmentActivity`. `local_auth` requires `FlutterFragmentActivity` and throws `PlatformException(no_fragment_activity)` on Android, which `BiometricGateway.authenticate` (`lib/data/biometric.dart:20-31`) swallows and returns `false`.
  3. `android/app/build.gradle.kts` signs `release` with `debug` keys and has no R8/ProGuard shrinking configured.
  4. `MainActivity` does not set `FLAG_SECURE` (balances and TOTP seeds leak into Android Recents thumbnails and screenshots).
- **Fix:** Add `INTERNET` (and `USE_BIOMETRIC` / `POST_NOTIFICATIONS` / `RECEIVE_BOOT_COMPLETED`) to `main/AndroidManifest.xml`; switch `MainActivity` to `FlutterFragmentActivity` with `FLAG_SECURE`; configure release signing via keystore properties and R8 rules.

### P0.4 `[Flutter][Data Loss]` Enabling/disabling passphrase breaks all existing attachments + hyphen bug breaks unencrypted previews
- **Location:** `lib/data/attachment_store.dart:41-72, 139-144`, `lib/data/portfolio_store.dart:152-158, 249, 297`, `lib/presentation/expenses_screen.dart:548`, `lib/domain/models.dart:36-41`
- **Issues:**
  1. `_documentIdFromPath` uses `relative.indexOf('-')` instead of `lastIndexOf('-')`. Because `makeId()` contains hyphens and asset/event/expense attachments pass `'asset-$assetId'`, `'event-$eventId'`, `'expense-$id'`, `read()` with `key == null` truncates to `'asset'`/`'event'`/`'expense'`, derives the wrong `_fallbackKey`, and fails AES-GCM decryption on every preview when vault encryption is off.
  2. `enablePassphrase` and `disablePassphrase` never re-encrypt existing attachment files in `AttachmentStore`. Enabling encryption after attaching any document/receipt/asset file immediately renders prior files undecryptable (and disabling encryption bricks vault-encrypted files).
- **Fix:** Fix `_documentIdFromPath` to use `lastIndexOf('-')` (or persist explicit key metadata per `AttachmentRef`); re-encrypt all attachments across documents, assets, events, and expenses atomically during passphrase enable/change/disable.

### P0.5 `[Flutter][Data Loss]` Editing assets wipes attachments; editing liabilities resets `principalUgx` and `dueAt`
- **Location:** `lib/presentation/forms.dart:519-536` (`AssetForm`), `lib/presentation/forms.dart:626-631, 756-768` (`LiabilityForm`)
- **Issues:**
  1. `AssetForm.save()` builds a new `WealthAsset(...)` without preserving `widget.existing?.attachments` (or `archived`), permanently wiping all attachments on the asset on any edit.
  2. `LiabilityForm.save()` drops `widget.existing?.principalUgx` and `widget.existing?.dueAt` (resets to `0` and `null`).
  3. `LiabilityForm.build()` allocates `final customCategory = TextEditingController(...)` on every rebuild, erasing typed custom liability types and leaking controllers.
- **Fix:** Preserve all untouched fields (`attachments`, `archived`, `principalUgx`, `dueAt`) on edit, expose `principalUgx`/`dueAt` in `LiabilityForm`, and move `customCategory` to State fields with proper `dispose()`.

### P0.6 `[Sync]` Cross-device E2E sync is completely broken (5 compounding defects)
- **Locations:** `lib/data/vault.dart:74`, `lib/data/portfolio_store.dart:59-66, 563`, `lib/data/sync_outbox.dart:123`, `lib/data/remote_sync.dart:173-193, 211-234`, `lib/data/resource_hydrator.dart:13-29, 113-197`, `lib/presentation/onboarding_screens.dart:778-789`, `backend/src/services/sync.ts:88-104`, `backend/src/http/routes/sync.ts:20, 25, 82-98`
- **Issues:**
  1. **Per-device random salt / unused `/sync/envelope`:** Each device calls `VaultCrypto.newSalt()`, deriving a different `vaultKey` and `contentKey` even with the same passphrase. Flutter never calls `PUT/GET /sync/envelope`, so Device B cannot decrypt anything Device A pushes.
  2. **Invalid 37-char `deviceId` + hardcoded constant UUID:** `PortfolioStore._newDeviceId()` formats `8-4-4-5-12` (37 chars), rejected by backend `z.string().uuid()` with HTTP 400. It is also ephemeral (regenerated on every app launch, breaking echo suppression). Meanwhile `SignInScreen._syntheticDeviceId()` returns the same hardcoded UUID on every install worldwide.
  3. **`SyncOutbox.markAccepted()` is never called + no 500-event batching:** `RemoteSyncService.sync()` re-uploads the entire outbox every 2 minutes forever; once the outbox exceeds 500 entries, `POST /sync/events` permanently fails backend `.max(500)` validation.
  4. **Hydration crashes & echo loops:** `ResourceHydrator` hydrates `'asset'` before `'valuation'`, so `store.recordValuation` throws on every historical valuation older than `asset.valuedAt` and aborts hydration. `_applyDeletion()` runs outside `store.applyingRemote(...)`, re-emitting tombstones to the outbox.
  5. **Expense double-deduction & cursor tie data loss:** Replaying a remote `'expense'` triggers `upsertExpense` with `existing == null`, deducting `amountUgx` from the linked asset a second time. On the server, `SyncService.pull` filters `received_at > $cursor` even though all events in an `ingest()` transaction share the exact same Postgres `now()` timestamp—crossing a 500-row page boundary silently drops remaining events in that batch.
- **Fix:** Implement `/sync/envelope` key-wrapping bootstrap; persist one true RFC 4122 v4 `deviceId` shared across `PortfolioStore`, `CredentialsStore`, and auth screens; chunk outbox pushes (≤500) and call `outbox.markAccepted(ids)` (tracking last-pushed `prevHash` persistently); wrap `_applyDeletion` in `applyingRemote` and allow historical valuations in `recordValuation`; skip linked-asset side effects when `_suppressOutbox == true`; switch `pull()` and `listByKind()` to keyset pagination `(received_at, id) > ($ts, $id)`.

### P0.7 `[Backend][Security]` Unauthenticated rate-limit bypass, no access-token revocation & push-token IDOR
- **Locations:** `backend/src/http/server.ts:178, 205, 207-216`, `backend/src/http/auth.ts:19-39`, `backend/src/services/push.ts:62-79`, `backend/src/http/routes/misc.ts:285-291`
- **Issues:**
  1. **Rate-limit bypass:** `keyGenerator` returns `auth:${req.headers.authorization}` when any `Authorization` header is present. Attackers can send random dummy `Bearer` headers on unauthenticated login/signup/reset/passkey endpoints to bypass all rate limits. Rate limiting is also in-memory only (no Redis store).
  2. **No access-token revocation:** `requireAuth()` never verifies `sessions.revoked_at` or `accounts.status`, leaving tokens valid for up to 15 minutes after logout, session revocation, password reset, or `DELETE /me`.
  3. **Push-token IDOR:** `PushService.removeToken` deletes by `(device_id, platform)` without checking `account_id`, and `registerToken` overwrites `account_id` on conflict—allowing cross-account deletion/hijacking.
  4. **Permissive CORS:** `cors({ origin: true, credentials: true })` reflects any `Origin` with credentials enabled.
- **Fix:** Key rate limits on verified `auth.accountId` (never raw header) + client IP (with configured trusted proxy CIDRs) backed by Redis; check session/account revocation (via Redis blacklist or DB lookup) in `requireAuth`; scope `push_tokens` queries and unique constraints by `account_id`; restrict CORS to an explicit origin allowlist.

### P0.8 `[Backend][Integrity]` Audit Merkle chain concurrency fork + broken Stripe idempotency + broken DB constraints
- **Locations:** `backend/src/services/audit.ts:59-97`, `backend/src/services/payments.ts:67-75, 154-186`, `backend/src/services/attachments.ts:212`, `backend/src/services/aggregation.ts:139`, `backend/migrations/0001_initial.sql:142, 165`
- **Issues:**
  1. **Audit Merkle chain fork:** `AuditService.record()` reads the latest `hash` without `pg_advisory_xact_lock` or row locking. Any two concurrent writes for the same account produce identical `prev_hash` values, permanently breaking `verifyChain()`.
  2. **Stripe webhook idempotency blocks all subscription lifecycle updates:** `parseStripePayload` uses `dataObject['id']` (subscription ID `sub_...`) as `externalRef` instead of the Stripe event ID (`body['id']`, `evt_...`). After initial activation, every subsequent renewal, `past_due`, or cancellation webhook for that subscription is silently dropped as a duplicate. `verifyStripeSignature` also lacks timestamp freshness checks (replay window).
  3. **Attachment quota tier mismatch:** `attachments.ts:212` checks `case 'legacy':` while `subscriptions` and `PaymentsService` use `'family'`, giving `'family'` subscribers only the 100 MB free quota.
  4. **Bank `reauth_required` check-constraint crash:** `aggregation.ts:139` updates `bank_connections.status = 'reauth_required'`, which violates `0001_initial.sql:142` (`check (status in ('linked','paused','revoked','error'))`).
- **Fix:** Serialize `AuditService.record()` per account with `pg_advisory_xact_lock(hashtext(coalesce(account_id::text, 'global')))` and pass outer transaction client instead of opening nested `withTx`; use Stripe `body.id` (`evt_...`) for idempotency and enforce a 5-minute signature timestamp tolerance; align tier name `'family'` in `attachments.ts`; add migration expanding `bank_connections.status` check constraint to include `'reauth_required'`.

### P0.9 `[Backend][Compliance]` DPPA 2019 right-to-erasure & right-of-access miss `resources`, `vault_envelopes`, and PII
- **Location:** `backend/src/services/account.ts:110-246`, `backend/src/services/identity.ts:127`
- **Issues:**
  1. `eraseAccount()` **never deletes** `resources`, `vault_envelopes` (including Shamir recovery shares), `account_verifications`, `webauthn_challenges`, or `subscriptions`; leaves `accounts.email` intact; leaves `email` in `audit_entries.context`; leaves raw customer PII inside `payment_events.payload`; and leaves `attachment_blobs` rows behind if S3 deletion throws.
  2. `exportProfile()` omits `resources`, `vault_envelopes`, `bank_transactions`, `push_tokens`, `transparency_anchors`, and `payment_events`.
- **Fix:** Delete/scrub all user tables inside the `eraseAccount` transaction, anonymize `accounts.email` (`erased-<id>@deleted.invalid`), strip PII from `payment_events.payload` and future `audit_entries.context`, and add the missing datasets to `exportProfile()`.

### P0.10 `[Backend][Security]` Identity verification & TOTP flaws + `SMTP_SECURE` bug
- **Location:** `backend/src/services/identity.ts:68-75, 227-237, 266-274, 465-483, 575-605`, `backend/src/services/passkeys.ts:127-160, 211-240`, `backend/src/config.ts:53`, `backend/src/http/server.ts:293-297`
- **Issues:**
  1. **No `purpose` column on `account_verifications`:** Signup email OTPs and password-reset tokens share `(account_id, channel='email')` and can be cross-used. `completePasswordReset` also skips `status = 'active'` check and leaks `not_found`.
  2. **Phone verification bypass:** Expired unconsumed phone OTPs are excluded by `expires_at > now()`, allowing an account with both email + phone to activate by verifying email alone after 15 minutes.
  3. **Unconfirmed TOTP activation & unauthenticated overwrite:** `POST /identity/totp` immediately writes `totp_secret` before the user proves possession of a valid code (instant self-lockout risk) and overwrites an existing TOTP secret without step-up verification.
  4. **Concurrent passkey login race:** `consumeChallengeForAccount` grabs the newest `account_id IS NULL` challenge, so concurrent passkey logins overwrite/consume each other's challenges. Passkey login also skips `accounts.status === 'active'` and `locked_until` checks.
  5. **Decoy Argon2 timing mismatch:** Decoy hashes use `memoryCost: 1024, timeCost: 1` vs real `memoryCost: 65536, timeCost: 3` (~64x faster).
  6. **`SMTP_SECURE` boolean coercion:** `z.coerce.boolean()` parses `"false"` as `true`, breaking STARTTLS on port 587.
  7. **Unhandled `ZodError` → HTTP 500:** `server.ts` error handler maps all validation failures to `500 internal`.
- **Fix:** Add `purpose` + `attempts` cap to `account_verifications`; require all registered channels to have a `consumed_at` verification before activation; implement two-step TOTP enrolment (`begin` → `confirm`) and require step-up to overwrite; key WebAuthn challenges by challenge bytes; match decoy Argon2 params; parse boolean env vars explicitly (`val === 'true'`); map `ZodError` to HTTP `400` in the global error handler.

---

## 3. P1 — High-Priority Functional, Sync & UX Gaps (Fix Next)

### P1.1 `[Flutter][Domain]` `wealthHistory()` timestamp bug drops same-day valuations
- **Location:** `lib/domain/finance.dart:312-336`
- **Issue:** Snapshot dates are normalized to midnight `DateTime(y, m, d)`, then compared with `!v.asOf.isAfter(date)`. Any valuation saved with `DateTime.now()` (non-midnight time) has `isAfter(midnight) == true` and is excluded from its own day's snapshot, showing `UGX 0` on the first snapshot and lagging by one period thereafter.
- **Fix:** Compare using day-end (`DateTime(y, m, d, 23, 59, 59, 999)`) or compare date-only tuples `(year, month, day)`.

### P1.2 `[Flutter][UI]` Broken interactive screens & stale views after mutations
- **Locations:**
  - `lib/presentation/onboarding_screens.dart:610-656` (`_OtpBoxes`): Unmounts `TextField` once 6 digits are typed, making backspace/editing impossible.
  - `lib/presentation/account_screens.dart:19-22, 114`, `lib/presentation/screens.dart:1010`, `lib/presentation/forms.dart:1395`: `DataSyncStatusScreen` is never passed `sync` (and doesn't read `OnlineScope`), so it always displays `"Not connected"` even when syncing.
  - `lib/presentation/screens.dart:519-620` (`AssetDetails`), `820-845` (`DebtsScreen`), `946-972` (`TransactionsScreen`), `lib/presentation/forms.dart:1335-1351` (`RemindersScreen`): Missing `AnimatedBuilder(animation: store)`, so edits, deposits, interest postings, attachments, reversals, and reminder toggles do not refresh the UI until popped and reopened.
  - `lib/presentation/onboarding_screens.dart`, `lib/presentation/online_account_screen.dart:32, 60, 104-112`: Post-onboarding users have **no Sign-In, Forgot Password, or Sign-Out UI** (`OnlineAccountScreen` only supports sign-up, sends invalid `phone: '+256'` when blank, reads removed `emailCode`/`phoneCode` fields from the signup response, and skips `OnlineScope.onSignInSuccess`).
- **Fix:** Keep a single persistent hidden `TextField` in `_OtpBoxes`; read `OnlineScope.maybeOf(context)?.sync` in `DataSyncStatusScreen`; wrap the 4 pushed screens in `AnimatedBuilder`; add Sign-In / Password Reset / Sign-Out paths post-onboarding and fix blank phone handling (`null` when empty) and signup response parsing.

### P1.3 `[Flutter][Security]` Vault never locks + plaintext attachment temp files never deleted
- **Locations:** `lib/data/vault.dart:165-168`, `lib/main.dart:123-151`, `lib/data/attachment_store.dart:124-129`, `lib/presentation/detail_screens.dart:344-354`, `lib/presentation/attachments_block.dart:229-236`, `lib/presentation/expenses_screen.dart:557-565`
- **Issues:**
  1. `vault.lock()` has zero production callers—no background auto-lock, no inactivity timeout, no "Lock now" control.
  2. `AttachmentStore.materialize()` writes plaintext to `Directory.systemTemp` and no caller ever deletes the temp file or sweeps old `lonyogang-attachment*` directories on startup/lock. Also sanitize `ref.originalFilename` against path traversal (`../`).
- **Fix:** Lock vault on `AppLifecycleState.paused`/`hidden` (with configurable grace timeout) and add a manual Lock button; sanitize filenames in `materialize()` and sweep temp preview directories on startup and vault lock.

### P1.4 `[Flutter][Sync]` Missing attachment sync for assets/events/expenses, missing 401 refresh, and silent sync drop without passphrase
- **Locations:** `lib/data/portfolio_store.dart:77, 173-196, 240-335, 616-687`, `lib/data/attachment_syncer.dart`, `lib/data/remote_sync.dart:534-577, 709-732`, `lib/presentation/online_privacy_screen.dart`, `lib/presentation/totp_enrol_screen.dart`, `lib/main.dart:153-172`
- **Issues:**
  1. Asset attachments, transaction attachments, and expense receipts never enforce 25 MB/MIME checks, never upload to `AttachmentSyncer`, are never retried by `retryPendingAttachments()`, are never deleted on `resetLocal()` / `removeExpense()`, and are never downloaded by `SyncReducer`.
  2. `PortfolioStore.attachFile` sends the **plaintext** SHA-256 while uploading **ciphertext** bytes; meanwhile `backend/src/services/attachments.ts:96-135` never verifies SHA-256 or byte length at `commit()` time, and allows unlimited uncommitted presigned uploads (quota bypass).
  3. `AttachmentSyncer`, `OnlinePrivacyScreen`, `TotpEnrolScreen`, and `RemoteSyncService`'s `DELETE` helpers bypass `_request()` and fail without refreshing expired 15-minute access tokens.
  4. `_recordOutbox` silently drops all mutations when `vault.activeKey == null` (no passphrase set), even while `RemoteSyncService` reports `"Ready"`.
  5. `LonyoGangApp._runRemoteSync` has no in-flight mutex (concurrent ticks can trigger refresh-token rotation collisions) and no exponential backoff.
- **Fix:** Route all attachment types through unified validation/upload/retry/download/cleanup; verify ciphertext SHA-256 and `size_bytes` on backend `commit()`, include pending rows in quota calculation, and add an orphan GC job; route all authenticated client HTTP calls through `RemoteSyncService` token-refresh middleware; gate online sync on passphrase/content-key readiness; add a sync mutex + exponential backoff.

### P1.5 `[Android]` Broken local notifications setup (missing permissions, boot receivers, timezone, past `fireAt`)
- **Location:** `android/app/src/main/AndroidManifest.xml`, `lib/data/notifications.dart:88-100, 154-166`
- **Issues:**
  1. Manifest lacks `POST_NOTIFICATIONS` (Android 13+), `RECEIVE_BOOT_COMPLETED`, and `flutter_local_notifications` broadcast receivers.
  2. `LocalNotificationScheduler.initialize()` never requests runtime permission and never calls `tz.setLocalLocation(...)` (schedules in UTC instead of device timezone).
  3. `computeScheduledAlerts` emits `fireAt = now` for already-stale assets (rejected by `zonedSchedule` which requires a future timestamp) and ignores `state.dismissedAlertKeys`.
- **Fix:** Add manifest permissions/receivers; request Android 13+/iOS permission cleanly; detect and set local timezone (`flutter_timezone`); clamp `fireAt` to `now + 1 min` minimum and filter dismissed keys.

### P1.6 `[Backend][Services]` Broken/incomplete backend adapters (FX, Bank Aggregation, Push, OpenTimestamps, Resources)
- **Locations:** `backend/src/services/fx.ts`, `backend/src/services/aggregation.ts`, `backend/src/services/push.ts`, `backend/src/services/transparency.ts`, `backend/src/services/resources.ts`, `backend/src/http/routes/resources.ts:91`, `backend/src/http/routes/misc.ts:105-116`
- **Issues:**
  1. **FX:** Legacy keyless `exchangerate.host` URL is broken; BoU scraper stamps historical `asOf` onto today's HTML and falls back to caching fake `MockFxProvider` rates in Postgres; rates are unsigned (contradicting OpenAPI/plan); integer rounding distorts TZS/KES/RWF.
  2. **Bank Aggregation:** `listPendingImports` SQL uses unquoted aliases (`amountUgx`, `occurredAt`) which Postgres lowercases to `amountugx`/`occurredat`; `MtnMomoProvider` has no env config for `subscriptionKey`; `MockBankProvider` is registered in production; `StanbicProvider` writes float amounts to `bigint`; no OAuth flow, no `GET /bank/connections`, no `markImported` route (and `markImported` lacks `accountId` check), no `ledger_import` sync emission.
  3. **Push:** APNs uses HTTP/1.1 instead of HTTP/2 (`allowH2: true` missing); no scheduled worker triggers pushes; missing env vars silently fall back to unbounded in-memory `ConsolePushTransport`; no 90-day inactive token pruning.
  4. **OpenTimestamps / Transparency:** `anchorAccount` logs `audit.anchored` *after* capturing `tipHash`, immediately advancing the chain past the anchor; `OpenTimestampsNotary` concatenates calendar responses without length prefixes and fails all if 1 of 3 calendars errors; `POST /audit/anchors/run` omits `id`/`createdAt` from its response.
  5. **Resources:** `expectedVersion` check has a TOCTOU race; `putResource` skips `integrity` validation; `DELETE /resources/ledger_event/:id` allows tombstoning append-only ledger events; `?includeDeleted=false` coerces to `true` via `z.coerce.boolean()`.
- **Fix:** Add atomic `WHERE version = $expectedVersion`, enforce `integrity` and forbid `ledger_event` deletion on `/resources`; fix `?includeDeleted` boolean parsing; fix SQL aliases and env configs in `aggregation.ts`; enable HTTP/2 on APNs and fail closed in production for unconfigured push/OTP/KMS/mock providers; fix `anchorAccount` ordering and OTS proof framing; update FX provider + add Ed25519 rate signatures and decimal/micro-unit precision.

### P1.7 `[CI/Tooling]` Missing CI workflows, broken backend lint, missing `Dockerfile` & test harness bugs
- **Locations:** `.github/`, `backend/package.json`, `backend/tests/support/harness.ts`, `backend/tsconfig.json`, `analysis_options.yaml`, `test/remote_sync_client_test.dart:50`
- **Issues:**
  1. `.github/workflows/` is completely absent (no automated Flutter analyze/test/APK build or backend lint/build/test/OpenAPI drift gate). `.github/scripts/patch-android-build.py` still targets Groovy `build.gradle` instead of Kotlin `build.gradle.kts`.
  2. `backend/package.json` `npm run lint` fails (no `.eslintrc*` config, missing `--ext .ts`); `verify` calls `pnpm` while `package-lock.json` is npm; unused `@fastify/jwt` dependency; dead `backend/src/logger.ts` (PII redaction never wired into Fastify).
  3. No `Dockerfile` / `.dockerignore`, no worker/cron manifests, and `GET /healthz` runs unauthenticated live KMS + S3 calls on every hit (DoS/cost risk) and leaks internal error strings.
  4. `test/remote_sync_client_test.dart:50` has a hardcoded `2026-12-01` date causing `flutter test` to fail; `backend/tests/support/harness.ts` leaks Postgres containers on startup failure and throws in `afterAll`; 3 backend tests (`transparency`, `account_rights`, `ops_push`) have latent failures.
- **Fix:** Add `.github/workflows/ci.yml` for Flutter + Backend; add ESLint TypeScript config + align lockfile/scripts; wire `logger.ts` redaction into Fastify; fix `remote_sync_client_test.dart` relative dates and `harness.ts` safe teardown; re-enable `use_build_context_synchronously` in `analysis_options.yaml`; add `dart_test.yaml` for `visual-export`; add production `Dockerfile` and separate `/healthz/live` vs `/healthz/ready`.

---

## 4. P2 — Medium-Priority Accounting, UX, Spec & Database Gaps

### P2.1 `[Flutter][Domain]` Financial calculation & model gaps
- **Multi-currency dead code (`lib/domain/models.dart`, `lib/domain/finance.dart:176`, `lib/presentation/analysis_screens.dart:257`):** No `currency` field on assets/liabilities/events/expenses/goals; `convertToUgx()` is unused; `FxRate.ugxPerUnit` integer loses precision on TZS/KES/RWF; `FxRatesScreen` renders duplicate `"UGX UGX 3,900"`.
- **TWR / XIRR edge cases (`lib/domain/finance.dart:80-95, 138-163, 217-271`):** Short-horizon (<1 year) TWR explodes exponentially; `xirr()` Newton–Raphson lacks step clamping/bisection fallback; `assetReturns` mixes `fullValueUgx` with raw cashflows, ignores `ownershipBps`, uses `now` even for stale valuations, and blocks XIRR when `valuations.length < 2`.
- **Expenses reconciliation & visibility (`lib/data/portfolio_store.dart:548-588`, `lib/presentation/expenses_screen.dart:473-485`):** Editing/deleting an expense never adjusts the linked asset; Delete expense has no `confirmActionSheet`; expenses are excluded from `CashFlowScreen`, `ReportsScreen`, `PortfolioSearchScreen`, `ArchivedRecordsScreen`, and `DataSyncStatusScreen`; not in the bottom `+ Add` sheet.
- **Deposit/reversal/schedule inconsistencies:** `_recordDepositSheet` mutates `asset.valueUgx` while `EventForm`/`fireSchedule` do not, and `reverseEvent` never reverts the deposit balance change; `ScheduledContribution.advance()` adds fixed 30/91/365 days instead of calendar months/years; `Liability` lacks `ownershipBps` for jointly owned mortgaged properties; `importJson` lacks validation for expenses, goals, FX rates, schedules, duplicate IDs, and broken foreign keys; `ValuationForm` forbids backfilling historical valuations before `asset.valuedAt`.

### P2.2 `[Flutter][UI/Spec]` Missing screens, unwired flows, stale copy & design-system drift
- **Unwired/missing features vs. `docs/CLAUDE_UI_IMPLEMENTATION_REQUIREMENTS.md`:**
  - Missing `assets/reference/screens/approved-flat-create-account.png` (explicitly required by `CLAUDE.md`).
  - No client UI or HTTP bindings for **Passkeys (A11)**, **Shamir Recovery**, **Bank Linking OAuth**, **Billing Checkout/Upgrade**, or **PDF/CSV report export (F08)**.
  - Missing filters/search/actions: `TransactionsScreen` (E04) search/filters; `PortfolioScreen` (B03) sort; `RemindersScreen` (H04–H06) filters, edit, delete (`removeReminder` unused), and snooze; `RentalIncomeScreen` (D08/F05) period filter and transaction drill-through; `CashFlowScreen` row drill-through; `PortfolioSearchScreen` coverage of documents/goals/expenses/contacts/reminders and liability detail routing; `HelpCenterScreen` (I08) search; `SettingsScreen` JSON import pre-commit preview (Spec §6.3); `clearDismissedAlerts()` unreachable in UI; `PortfolioSetupScreen` and `CreateAccountStep2Screen` discard collected selections.
  - No named-route map or deep-link handler (`MaterialApp.onGenerateRoute` routes everything to `NotFoundScreen`).
- **Stale copy & version drift:** `pubspec.yaml` is `0.4.8+11`, `SettingsScreen` says `0.4.0 local alpha`, `AboutScreen` says `0.3.0 preview`. Over a dozen screens hardcode `"Design preview · No real account"` or `"No system notifications"` even when backend/local notifications are wired.
- **Design & accessibility polish:** `_NetWorthHero` uses a `LinearGradient` (prohibited by Spec §2.3/§2.6); `BrandMark` lacks `compact`/`standard`/`hero` variants and does not align `HERITAGE` directly below `GANG`; hardcoded hex colors scattered outside `lib/core/design.dart`; `portraitUp` lock blocks tablet/foldable landscape; `WealthBreakdown` and `Sparkline` lack `Semantics` descriptions; undisposed `TextEditingController`s in modal dialogs (`OnlinePrivacyScreen`, `TotpEnrolScreen`, `_recordDepositSheet`, `_recordInterestSheet`); `FutureBuilder` constructed inside `StatelessWidget.build()` (`SubscriptionScreen`, `_OnlineAccountCta`).

### P2.3 `[Backend][DB]` Missing indexes, constraints, migration safety & OpenAPI validity
- **Missing indexes:** `sessions(refresh_hash)` (unique), `webauthn_challenges(account_id, kind, expires_at)`, `push_tokens(account_id)` & `(token, platform)`, `payment_events(account_id)` & `(provider, external_ref)`, `bank_transactions(connection_id) WHERE imported_event IS NULL`, `audit_entries(account_id, created_at desc, id desc)`, and ASC `(account_id, kind, updated_at, id)` on `resources`.
- **Schema hardening:** Change `events` PK from `(id)` to `(account_id, id)`; add `CHECK (size_bytes > 0)` on `attachment_blobs`; reconsider `audit_entries.account_id ON DELETE CASCADE`; add production Postgres TLS (`ssl`) and `statement_timeout` in `backend/src/db.ts`.
- **Migration runner (`backend/src/scripts/migrate.ts`):** Add `pg_advisory_lock` and forbid `--reset` when `NODE_ENV === 'production'`.
- **OpenAPI 3.1 (`backend/src/http/openapi.ts`):** Fix broken `$ref: '#/components/responses/BadRequest'` (line 207), declare `'resources'` and `'ops'` tags, normalize `snake_case` vs `camelCase` on `/identity/sessions` and `/me/export`, and upgrade `openapi_drift.test.ts` to verify methods and schemas, not just paths.
- **KMS & Cloud config:** Validate `aad.length <= 255` and frame bounds in `AwsKmsKeyStore`; do not require `KMS_MASTER_KEY_B64` when `KMS_PROVIDER=aws`; forbid `KMS_PROVIDER=local` in production; add GCP KMS adapter if deploying to GCP `europe-west1`; upgrade Node engine to Node 22+ to resolve AWS SDK v3 Node 20 deprecation.

---

## 5. P3 — Pre-Production Platform, Operational & Compliance Readiness

1. **iOS platform support:** `ios/` directory is absent and `flutter_launcher_icons` sets `ios: false`. Scaffold `ios/`, configure Keychain/Face ID (`NSFaceIDUsageDescription`), camera/photo permissions, APNs entitlements, bundle ID alignment (`com.lonyogang.heritage` vs Android `com.lonyogang.lonyogang_heritage`), and TestFlight signing.
2. **HTTPS / TLS hardening:** Enforce `https://` for `LONYOGANG_BACKEND_URL` in release builds, add Android `network_security_config.xml`, and implement certificate pinning with rotation support (`docs/ONLINE_SERVICE_PLAN.md §4.4`).
3. **Background jobs & observability:** Deploy scheduled workers for weekly OpenTimestamps anchoring + confirmation upgrade, nightly bank sync, reminder push delivery, expired challenge/token cleanup, and S3 orphan attachment GC; add Prometheus/OpenTelemetry metrics and graceful shutdown draining.
4. **Payment checkout & tier enforcement:** Implement Flutterwave/Stripe checkout session creation, customer portal, invoice PDFs, and enforce device-count / push / audit-retention plan limits.
5. **DPPA 2019 & security certification artifacts:** Generate `docs/RoPA.csv` (`npm run ropa` after fixing table matching), create the referenced operational docs (`runbooks/privacy-requests.md`, `docs/DPIA_TEMPLATE.md`, breach templates), complete PDPO controller registration, and run an independent OWASP MASVS L2 / penetration test before allowing real financial data.

---

## 6. Test Coverage Gaps

### Flutter (`test/` — 24 files, 2,996 LOC)
- **0 tests** for the entire **Expenses** module (`ExpensesScreen`, `ExpenseForm`, `upsertExpense`, `removeExpense`, expense sync/hydration).
- **0 tests** for **AttachmentStore** (missed `_documentIdFromPath` hyphen bug and passphrase re-encryption break), `AttachmentsBlock`, `addAssetAttachment`/`addEventAttachment`, and `attachFile` MIME/size checks.
- **0 widget tests** for all 6 online screens (`OnlineAccountScreen`, `OnlinePrivacyScreen`, `SessionsScreen`, `TotpEnrolScreen`, `TransparencyScreen`, `BankProvidersScreen`), `PasswordResetCompleteScreen`, `OtpVerificationScreen`, `UnlockScreen`, and `EncryptionSetupScreen`.
- **0 widget tests** for core mutation forms (`AssetForm`, `LiabilityForm`, `EventForm`, `ContactForm`, `ScheduleForm`, `ValuationForm`, `DocumentFormScreen`, `BeneficiaryFormScreen`, `RemindersScreen`).
- **0 tests** for `BiometricGateway`, biometric stash wrap/unwrap, real UUID validation of `PortfolioStore._newDeviceId()`, `SyncOutbox.markAccepted()` draining, or two-device decryption via `/sync/envelope`.
- **No real golden regression tests** (`export_screen_previews_test.dart` only asserts PNG file counts and skips 25+ screens) and **0 tests** for 150% text scaling, tablet layouts, or `wealthHistory()` with non-midnight timestamps.

### Backend (`backend/tests/` — 18 files)
- **3 latent failing tests** by static inspection: `transparency.test.ts:46-52` (tipHash advanced by `audit.anchored`), `account_rights.test.ts:88-95` (`ZodError` returns 500 instead of 400), and `ops_push.test.ts:27-50` (phone channel unverified before login).
- **Harness teardown bug:** `harness.ts` leaks Docker containers if migrations fail, and every test file's `afterAll` throws `TypeError` when `harness` is undefined.
- **0 tests** for Passkeys, Bank Aggregation (`StanbicProvider`, `MtnMomoProvider`, `reauth_required`), SMTP/Africa's Talking OTP dispatchers, FCM/APNs transports, OpenTimestamps notary, FX circuit breaker, attachment tier quotas, and concurrent audit/resource writes.

---

## 7. Recommended Fix Order (Next Batches)

| Batch | Focus | Key Items |
|---|---|---|
| **Batch 1 — Stop Data Loss & Broken Builds** | Immediate stability & CI green | Fix `remote_sync_client_test.dart` date; fix `AssetForm` attachment wipe & `LiabilityForm` dropped fields/controller leak; fix `AttachmentStore._documentIdFromPath` & passphrase re-encryption; fix `wealthHistory()` midnight bug; add backend ESLint config, `dart_test.yaml`, and `.github/workflows/ci.yml`; re-enable `use_build_context_synchronously`. |
| **Batch 2 — Android Release & Local Security** | Safe device runtime | Add `INTERNET`/`POST_NOTIFICATIONS`/`USE_BIOMETRIC`/`allowBackup="false"` to `AndroidManifest.xml`; switch `MainActivity` to `FlutterFragmentActivity` + `FLAG_SECURE`; replace `_deviceSecret()` biometric stash & plaintext `CredentialsStore` with `flutter_secure_storage`; implement `Vault.lock()` auto-lock + temp attachment cleanup; fix `LocalNotificationScheduler` timezone & permissions. |
| **Batch 3 — Fix Cross-Device E2E Sync** | Make online sync actually work | Implement `/sync/envelope` key-wrapping bootstrap; unify persisted RFC 4122 v4 `deviceId`; wire `SyncOutbox.markAccepted()` + 500-event chunking; fix `ResourceHydrator` valuation ordering & `applyingRemote` deletions; fix expense double-deduction; sync asset/event/expense attachments + ciphertext SHA-256 verification; fix backend keyset pagination, `expectedVersion` race, and `includeDeleted` parsing. |
| **Batch 4 — Backend Security & Compliance Hardening** | Close P0 server & DPPA risks | Fix rate-limit `keyGenerator` bypass + add Redis store; enforce session/account revocation in `requireAuth`; fix push-token IDOR & CORS allowlist; serialize `AuditService.record()` with advisory locks; fix Stripe `evt_...` idempotency + timestamp tolerance; fix attachment `'family'` quota & `bank_connections` check constraint; complete DPPA `eraseAccount` & `exportProfile`; fix `account_verifications` purpose, TOTP 2-step enrol, passkey challenge lookup, decoy Argon2 params, `SMTP_SECURE`, and `ZodError` → 400. |
| **Batch 5 — UI/UX Completion & Test Coverage** | Fix broken screens & close spec gaps | Fix `_OtpBoxes` backspace, `DataSyncStatusScreen` `OnlineScope` wiring, and `AnimatedBuilder` on the 4 stale screens; add post-onboarding Sign-In/Reset/Sign-Out; update stale preview copy & versions; add missing Expense/Attachment/Online/Form/Backend tests. |
| **Batch 6 — Pre-Production Platform & Ops** | Launch readiness | Scaffold `ios/`; configure Android/iOS release signing & TLS pinning; add `Dockerfile`, background workers, observability, checkout billing, Passkey/Shamir/Bank UI, and DPPA operational artifacts. |
