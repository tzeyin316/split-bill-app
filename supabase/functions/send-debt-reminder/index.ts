// supabase/functions/send-debt-reminder/index.ts
//
// Called from GroupHomeController.sendDebtReminder() when the creditor taps
// "Remind" on a debt. Body: { group_id, debtor_member_id, creditor_member_id,
// amount, currency }.
//
// Why the lookup happens here and not in Flutter: GroupRepository.pullMembers
// deliberately nulls out user_id for every member except the signed-in user
// (privacy — see group_repository.dart), so the local SQLite `profile` table
// only ever has one row. The debtor's email genuinely does not exist on the
// device. This function uses the service-role key to do that one lookup,
// scoped to exactly the two members involved, and nothing else.
//
// Security: amount/currency are only used for the email's wording — they are
// NOT trusted for authorization. Before sending anything, this function
// independently verifies (via the service-role client) that the caller's own
// JWT maps to creditor_member_id inside group_id.
//
// Sends via EmailJS's REST API (https://api.emailjs.com/api/v1.0/email/send)
// — plain HTTPS, so unlike Gmail SMTP there's no Deno Deploy port-blocking
// concern. Requires EMAILJS_PRIVATE_KEY to be passed as accessToken, since
// this is a non-browser (server-side) call — EmailJS rejects API calls
// without either that or "Allow non-browser API calls" enabled in the
// EmailJS dashboard.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers":
    "authorization, x-client-info, apikey, content-type",
};

function json(body: unknown, status: number) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }

  try {
    const { group_id, debtor_member_id, creditor_member_id, amount, currency } =
      await req.json();

    if (
      !group_id || !debtor_member_id || !creditor_member_id ||
      amount === undefined || amount === null || !currency
    ) {
      return json({ error: "Missing required fields." }, 400);
    }

    const authHeader = req.headers.get("Authorization");
    if (!authHeader) {
      return json({ error: "Missing authorization." }, 401);
    }

    // Scoped to the caller's own JWT — only used to identify who's calling.
    const supabaseAuth = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_ANON_KEY")!,
      { global: { headers: { Authorization: authHeader } } },
    );

    const { data: userData, error: userError } = await supabaseAuth.auth
      .getUser();
    if (userError || !userData?.user) {
      return json({ error: "Invalid session." }, 401);
    }
    const callerUserId = userData.user.id;

    // Service-role client — bypasses RLS. Only used for the two lookups
    // below, both scoped to member rows explicitly named in the request.
    const supabaseAdmin = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY")!,
    );

    // Confirm the caller really is the creditor on this debt, in this group.
    const { data: creditorMember, error: creditorErr } = await supabaseAdmin
      .from("member")
      .select("member_id, user_id, group_id, display_name")
      .eq("member_id", creditor_member_id)
      .eq("group_id", group_id)
      .maybeSingle();

    if (creditorErr) {
      console.error("[send-debt-reminder] creditor lookup failed:", creditorErr);
      return json({ error: "Could not send reminder. Please try again." }, 500);
    }
    if (!creditorMember || creditorMember.user_id !== callerUserId) {
      return json({ error: "You're not authorized to send this reminder." }, 403);
    }

    // Look up the debtor's linked account, email, and status. Status is a
    // server-side backstop — the Flutter client already hides Remind for
    // non-active members, but that's a UI convenience, not a security or
    // correctness boundary on its own.
    const { data: debtorMember, error: debtorErr } = await supabaseAdmin
      .from("member")
      .select("member_id, user_id, group_id, display_name, status")
      .eq("member_id", debtor_member_id)
      .eq("group_id", group_id)
      .maybeSingle();

    if (debtorErr) {
      console.error("[send-debt-reminder] debtor lookup failed:", debtorErr);
      return json({ error: "Could not send reminder. Please try again." }, 500);
    }
    if (!debtorMember) {
      return json({ error: "Member not found." }, 404);
    }
    if (!debtorMember.user_id) {
      return json({
        error:
          "This member hasn't joined the app yet, so there's no email on file.",
      }, 400);
    }
    if (debtorMember.status !== "active") {
      return json({
        error: "This member is no longer active in the group.",
      }, 400);
    }

    const { data: debtorProfile, error: profileErr } = await supabaseAdmin
      .from("profile")
      .select("email")
      .eq("user_id", debtorMember.user_id)
      .maybeSingle();

    if (profileErr || !debtorProfile?.email) {
      return json({ error: "No email on file for this member." }, 400);
    }

    // Syntax check — catches obvious garbage/placeholder values. Real risk
    // here: Supabase Auth signup can succeed with "confirm email" disabled,
    // so nothing upstream ever guaranteed this string is email-shaped.
    // Deliberately simple (not full RFC 5322) — just enough to reject
    // input that couldn't possibly be a real address before spending an
    // EmailJS call on it.
    const EMAIL_SYNTAX_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
    if (!EMAIL_SYNTAX_RE.test(debtorProfile.email)) {
      return json({
        error: "This member's email on file doesn't look valid.",
      }, 400);
    }

    // Domain-level check — confirms the domain has mail servers at all
    // (MX records), catching typo'd/nonexistent domains (e.g. "@gmial.com")
    // without a paid verification service. This still cannot confirm the
    // specific mailbox exists on a domain that IS real (e.g. a mistyped
    // Gmail address) — that's only ever knowable via a bounce, which
    // EmailJS's REST API doesn't report back to us. So "success" below
    // still means "handed off for delivery", not "confirmed delivered" —
    // this narrows the false-success window, it doesn't close it entirely.
    const domain = debtorProfile.email.split("@")[1];
    try {
      const mxRecords = await Deno.resolveDns(domain, "MX");
      if (!mxRecords || mxRecords.length === 0) {
        return json({
          error: "This member's email domain can't receive mail.",
        }, 400);
      }
    } catch (e) {
      // NXDOMAIN/no-MX lands here too (Deno throws rather than returning
      // empty in that case) — treat as invalid. But if resolveDns itself
      // isn't available/permitted in this Edge Runtime, that would also
      // throw here and we'd wrongly block every reminder on an
      // environment issue rather than a real invalid domain. Log loudly
      // so that's visible, and fail open (continue to send) rather than
      // silently blocking a feature that otherwise works.
      console.error("[send-debt-reminder] MX lookup failed:", domain, e);
      if (e instanceof Deno.errors.NotFound) {
        return json({
          error: "This member's email domain can't receive mail.",
        }, 400);
      }
    }

    const { data: groupRow } = await supabaseAdmin
      .from("group")
      .select("group_name")
      .eq("group_id", group_id)
      .maybeSingle();

    const debtorName = debtorMember.display_name || "there";
    const creditorName = creditorMember.display_name || "A group member";
    const groupName = groupRow?.group_name || "your group";
    const formattedAmount = `${currency} ${Number(amount).toFixed(2)}`;

    const emailjsRes = await fetch(
      "https://api.emailjs.com/api/v1.0/email/send",
      {
        method: "POST",
        headers: { "content-type": "application/json" },
        body: JSON.stringify({
          service_id: Deno.env.get("EMAILJS_SERVICE_ID"),
          template_id: Deno.env.get("EMAILJS_TEMPLATE_ID"),
          user_id: Deno.env.get("EMAILJS_PUBLIC_KEY"),
          accessToken: Deno.env.get("EMAILJS_PRIVATE_KEY"),
          template_params: {
            to_email: debtorProfile.email,
            debtor_name: debtorName,
            creditor_name: creditorName,
            amount: formattedAmount,
            group_name: groupName,
          },
        }),
      },
    );

    if (!emailjsRes.ok) {
      // EmailJS returns a plain-text body (not JSON) on both success ("OK")
      // and failure (an error description) — read as text either way.
      const errText = await emailjsRes.text();
      console.error(
        "[send-debt-reminder] EmailJS error:",
        emailjsRes.status,
        errText,
      );
      return json({ error: "Failed to send email. Please try again." }, 502);
    }

    return json({ success: true }, 200);
  } catch (e) {
    console.error("[send-debt-reminder] unexpected error:", e);
    return json({ error: "Unexpected error. Please try again." }, 500);
  }
});