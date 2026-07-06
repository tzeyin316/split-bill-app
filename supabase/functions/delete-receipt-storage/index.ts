// delete-receipt-storage
//
// Removes a receipt's uploaded file from the `receipts` Storage bucket
// whenever its `receipt` table row is deleted — called by a Database
// Webhook (or SQL trigger) on `AFTER DELETE ON public.receipt`.
//
// This is the one place that has to handle every path that can delete a
// receipt row: KongsiLah's own immediate delete-push, its periodic
// SyncService retry, and Supabase's own `ON DELETE CASCADE` when a whole
// expense is deleted. A client-side call would need to be duplicated at
// each of those call sites and would still miss the cascade case — a
// DB-level trigger only has to exist once.
//
// Expects the standard Supabase Database Webhook payload shape:
//   { type: "DELETE", table: "receipt", schema: "public",
//     record: null, old_record: { ...deleted row... } }
//
// Deploy: supabase functions deploy delete-receipt-storage
// This function is invoked by Postgres (a webhook/trigger), never by an
// end user's session, so it should be deployed with JWT verification
// switched off:
//   supabase functions deploy delete-receipt-storage --no-verify-jwt
// SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY are already available to every
// Edge Function automatically — no need to set them yourself.

import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const supabaseUrl = Deno.env.get('SUPABASE_URL')!;
const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!;

interface ReceiptWebhookPayload {
  type: string;
  table: string;
  schema: string;
  record: Record<string, unknown> | null;
  old_record: { receipt_id?: string; online_path?: string | null } | null;
}

function jsonResponse(body: unknown, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}

Deno.serve(async (req) => {
  let payload: ReceiptWebhookPayload;
  try {
    payload = await req.json();
  } catch (e) {
    console.error('delete-receipt-storage: invalid JSON body', e);
    return jsonResponse({ error: 'invalid JSON body' }, 400);
  }

  // Defensive: only ever expect DELETE events on `receipt`. Anything else
  // arriving here means the webhook/trigger is misconfigured — surfacing
  // that as a 400 is more useful than silently doing nothing.
  if (payload.type !== 'DELETE' || payload.table !== 'receipt') {
    return jsonResponse(
      { skipped: true, reason: `unexpected event: ${payload.type} on ${payload.table}` },
      400,
    );
  }

  const onlinePath = payload.old_record?.online_path;
  if (!onlinePath) {
    // Receipt was deleted before it ever finished uploading (online_path
    // was never set) — nothing in Storage to clean up. Not an error.
    return jsonResponse({ skipped: true, reason: 'no online_path on deleted row' }, 200);
  }

  const supabase = createClient(supabaseUrl, serviceRoleKey);
  const { error } = await supabase.storage.from('receipts').remove([onlinePath]);

  if (error) {
    console.error(`delete-receipt-storage: failed to remove ${onlinePath}:`, error.message);
    // 500 so a Database Webhook's own retry policy (if configured) gets a
    // chance to retry — a transient Storage error shouldn't just be lost.
    return jsonResponse({ error: error.message, path: onlinePath }, 500);
  }

  return jsonResponse({ deleted: onlinePath }, 200);
});
