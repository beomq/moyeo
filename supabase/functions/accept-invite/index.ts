import { createClient } from "https://esm.sh/@supabase/supabase-js@2.107.0";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type"
} as const;

type AcceptInviteBody = {
  readonly token?: unknown;
};

function jsonResponse(body: object, status: number): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" }
  });
}

Deno.serve(async (request: Request): Promise<Response> => {
  if (request.method === "OPTIONS") {
    return new Response("ok", { headers: corsHeaders });
  }
  if (request.method !== "POST") {
    return jsonResponse({ error: "method_not_allowed" }, 405);
  }

  const body: AcceptInviteBody = await request.json();
  if (typeof body.token !== "string" || body.token.length < 16) {
    return jsonResponse({ error: "invalid_token" }, 400);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  if (supabaseUrl === undefined || anonKey === undefined) {
    return jsonResponse({ error: "missing_environment" }, 500);
  }

  const client = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: request.headers.get("Authorization") ?? "" } }
  });
  const { data, error } = await client.rpc("accept_trip_invite", { p_token: body.token });
  if (error !== null) {
    return jsonResponse({ error: error.message }, 409);
  }
  return jsonResponse({ tripId: data, role: "viewer" }, 200);
});
