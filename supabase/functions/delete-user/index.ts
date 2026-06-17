import { createClient } from 'npm:@supabase/supabase-js@2';

Deno.serve(async (req: Request) => {
  if (req.method !== 'POST') {
    return new Response('Method Not Allowed', { status: 405 });
  }

  const authHeader = req.headers.get('Authorization');
  if (!authHeader) {
    return new Response(JSON.stringify({ error: 'Missing Authorization header' }), {
      status: 401,
      headers: { 'Content-Type': 'application/json' },
    });
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL')!;
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY')!;
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');

  if (!serviceRoleKey) {
    console.error('SUPABASE_SERVICE_ROLE_KEY is not set');
    return new Response(JSON.stringify({ error: 'Server misconfiguration' }), {
      status: 500,
      headers: { 'Content-Type': 'application/json' },
    });
  }

  // Verify the calling user's JWT
  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
  });

  const { data: { user }, error: userError } = await userClient.auth.getUser();
  if (userError || !user) {
    console.error('Auth verification failed:', JSON.stringify(userError));
    return new Response(JSON.stringify({ error: 'Unauthorized' }), {
      status: 401,
      headers: { 'Content-Type': 'application/json' },
    });
  }

  const adminClient = createClient(supabaseUrl, serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });

  // 1. Set member status to 'left' for all group memberships (non-fatal)
  const { error: memberError } = await adminClient
    .from('member')
    .update({ status: 'left' })
    .eq('user_id', user.id);

  if (memberError) {
    console.error('Failed to update member status:', JSON.stringify(memberError));
  }

  // 2. Mark profile as deleted (non-fatal)
  const { error: profileError } = await adminClient
    .from('profile')
    .update({ status: 'deleted' })
    .eq('user_id', user.id);

  if (profileError) {
    console.error('Failed to update profile status:', JSON.stringify(profileError));
  }

  // 3. Delete the auth user
  const deleteRes = await fetch(
    `${supabaseUrl}/auth/v1/admin/users/${user.id}`,
    {
      method: 'DELETE',
      headers: {
        'apikey': serviceRoleKey,
        'Authorization': `Bearer ${serviceRoleKey}`,
        'Content-Type': 'application/json',
      },
    }
  );

  if (!deleteRes.ok) {
    const body = await deleteRes.text();
    console.error(`Failed to delete auth user: status=${deleteRes.status} body=${body}`);
    return new Response(
      JSON.stringify({ error: `Failed to delete auth user: ${body}` }),
      { status: 500, headers: { 'Content-Type': 'application/json' } }
    );
  }

  return new Response(JSON.stringify({ success: true }), {
    status: 200,
    headers: { 'Content-Type': 'application/json' },
  });
});