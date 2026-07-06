-- Cleans up a receipt's file in Storage whenever its `receipt` row is
-- deleted — covers KongsiLah's own delete-push paths *and* Supabase's own
-- ON DELETE CASCADE when a whole expense is removed, since this fires at
-- the database level regardless of what triggered the row delete.
--
-- Prerequisites (run once, in order):
--   1. Deploy the Edge Function first:
--        supabase functions deploy delete-receipt-storage --no-verify-jwt
--   2. Store the service-role key in Vault (Table Editor > Vault, or SQL):
--        select vault.create_secret(
--          '<your-service-role-key>',
--          'service_role_key'
--        );
--      Keeping the real key out of this file is the whole point of using
--      Vault here — this migration can be committed/shared safely.
--   3. Replace <project-ref> below with your actual project ref before
--      running this file.

create extension if not exists pg_net;

create or replace function public.trigger_delete_receipt_storage()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  service_key text;
begin
  -- Nothing was ever uploaded for this receipt — no Storage object exists
  -- to remove, so don't bother making the HTTP call at all.
  if old.online_path is null then
    return old;
  end if;

  select decrypted_secret into service_key
  from vault.decrypted_secrets
  where name = 'service_role_key';

  if service_key is null then
    -- Fail loud in the Postgres logs rather than silently skip — a
    -- missing secret means every receipt delete from now on is leaking
    -- Storage objects, which is exactly the bug this trigger exists to
    -- close.
    raise warning
      'trigger_delete_receipt_storage: service_role_key not found in Vault; skipping cleanup for %',
      old.online_path;
    return old;
  end if;

  -- Fire-and-forget async call — pg_net queues the request and returns
  -- immediately, so the DELETE itself isn't slowed down by Storage/network
  -- latency, and a failure here can't roll back or block the delete.
  perform net.http_post(
    url := 'https://csvefnpemohtskhvkmfo.supabase.co/functions/v1/delete-receipt-storage',
    headers := jsonb_build_object(
      'Content-Type', 'application/json',
      'Authorization', 'Bearer ' || service_key
    ),
    body := jsonb_build_object(
      'type', 'DELETE',
      'table', 'receipt',
      'schema', 'public',
      'record', null,
      'old_record', to_jsonb(old)
    )
  );

  return old;
end;
$$;

drop trigger if exists on_receipt_delete_cleanup_storage on public.receipt;

create trigger on_receipt_delete_cleanup_storage
  after delete on public.receipt
  for each row
  execute function public.trigger_delete_receipt_storage();
