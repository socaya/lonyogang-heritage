-- 0007_cloud_hardening.sql
-- Fixes bank_transactions.imported_event FK mismatch (mobile posts logical
-- LedgerEvent IDs, not outbox event ULIDs), adds persistent dismiss for
-- pending bank imports, adds recovery_wrapped_key for Shamir vault recovery,
-- adds TOTP replay protection column, and adds hot-path indexes.

alter table bank_transactions
  drop constraint if exists bank_transactions_imported_event_fkey;

alter table bank_transactions
  add column if not exists dismissed_at timestamptz;

create index if not exists idx_bank_transactions_pending_active
  on bank_transactions (connection_id, occurred_at desc)
  where imported_event is null and dismissed_at is null;

alter table vault_envelopes
  add column if not exists recovery_wrapped_key bytea;

alter table accounts
  add column if not exists last_totp_step bigint;

create index if not exists idx_bank_connections_account_linked
  on bank_connections (account_id, linked_at desc);

create index if not exists idx_sessions_account_created
  on sessions (account_id, created_at desc);

insert into schema_migrations(version) values ('0007_cloud_hardening')
on conflict (version) do nothing;
