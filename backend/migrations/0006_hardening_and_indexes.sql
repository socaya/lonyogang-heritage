-- Security hardening, DPPA erasure support, integrity constraints & hot-path indexes.

-- 1. Separate signup OTPs from password-reset tokens & cap failed verification attempts.
alter table account_verifications
  add column if not exists purpose  text not null default 'signup'
    check (purpose in ('signup', 'password_reset')),
  add column if not exists attempts integer not null default 0;

create index if not exists idx_account_verifications_lookup
  on account_verifications(account_id, channel, purpose, consumed_at);

-- 2. Two-step TOTP enrolment (never lock out a user before they verify a live code).
alter table accounts
  add column if not exists pending_totp_secret text;

-- 3. Allow AggregationService to mark expired bank tokens as 'reauth_required'.
alter table bank_connections
  drop constraint if exists bank_connections_status_check;

alter table bank_connections
  add constraint bank_connections_status_check
  check (status in ('linked', 'paused', 'revoked', 'error', 'reauth_required'));

-- 4. Fix push_tokens IDOR by scoping uniqueness to (account_id, device_id, platform).
alter table push_tokens
  drop constraint if exists push_tokens_device_id_platform_key;

create unique index if not exists idx_push_tokens_account_device_platform
  on push_tokens(account_id, device_id, platform);

create index if not exists idx_push_tokens_account
  on push_tokens(account_id);

create index if not exists idx_push_tokens_token_platform
  on push_tokens(token, platform);

-- 5. Hot-path & security indexes.
create unique index if not exists idx_sessions_refresh_hash
  on sessions(refresh_hash);

create index if not exists idx_webauthn_challenges_challenge
  on webauthn_challenges(challenge);

create index if not exists idx_webauthn_challenges_expires
  on webauthn_challenges(expires_at);

create index if not exists idx_payment_events_account
  on payment_events(account_id);

create index if not exists idx_payment_events_provider_ref
  on payment_events(provider, external_ref);

create index if not exists idx_bank_transactions_pending
  on bank_transactions(connection_id)
  where imported_event is null;

create index if not exists idx_audit_entries_account_order
  on audit_entries(account_id, created_at desc, id desc);

create index if not exists idx_resources_account_kind_asc
  on resources(account_id, kind, updated_at asc, id asc);

-- 6. Sub-shilling FX precision (micro-UGX: 1 UGX = 1,000,000 micros).
alter table fx_rates_cache
  add column if not exists ugx_per_unit_micros bigint;

-- 7. Enforce positive attachment sizes at DB layer.
alter table attachment_blobs
  drop constraint if exists attachment_blobs_size_positive;

alter table attachment_blobs
  add constraint attachment_blobs_size_positive check (size_bytes > 0);

insert into schema_migrations(version) values ('0006_hardening_and_indexes')
  on conflict do nothing;
