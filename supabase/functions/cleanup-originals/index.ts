import { createClient } from "https://esm.sh/@supabase/supabase-js@2.107.0";

type ExpiredPhotoOriginal = {
  readonly original_url: string | null;
};

function jsonResponse(body: object, status: number): Response {
  return new Response(JSON.stringify(body), { status, headers: { "Content-Type": "application/json" } });
}

function originalStoragePaths(rows: readonly ExpiredPhotoOriginal[] | null): readonly string[] {
  if (rows === null) {
    return [];
  }
  return rows.flatMap((row) => (row.original_url === null ? [] : [row.original_url]));
}

function requestSecret(request: Request): string | null {
  const authorization = request.headers.get("Authorization");
  if (authorization?.startsWith("Bearer ")) {
    return authorization.slice("Bearer ".length);
  }
  return request.headers.get("x-cleanup-secret");
}

Deno.serve(async (request: Request): Promise<Response> => {
  const cleanupSecret = Deno.env.get("CLEANUP_CRON_SECRET");
  if (cleanupSecret === undefined) {
    return jsonResponse({ error: "missing_cleanup_secret" }, 500);
  }
  if (requestSecret(request) !== cleanupSecret) {
    return jsonResponse({ error: "unauthorized" }, 401);
  }

  const supabaseUrl = Deno.env.get("SUPABASE_URL");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (supabaseUrl === undefined || serviceRoleKey === undefined) {
    return jsonResponse({ error: "missing_environment" }, 500);
  }
  const client = createClient(supabaseUrl, serviceRoleKey);
  const { data: expiredRows, error: selectError } = await client
    .from("photos")
    .select("original_url")
    .not("original_url", "is", null)
    .lt("original_expires_at", new Date().toISOString());
  if (selectError !== null) {
    return jsonResponse({ error: selectError.message }, 500);
  }
  const paths = originalStoragePaths(expiredRows);
  if (paths.length > 0) {
    const { error: removeError } = await client.storage.from("trip-assets").remove(paths);
    if (removeError !== null) {
      return jsonResponse({ error: removeError.message }, 500);
    }
  }
  const { data, error } = await client.rpc("mark_expired_originals_deleted");
  if (error !== null) {
    return jsonResponse({ error: error.message }, 500);
  }
  return jsonResponse({ cleaned: Array.isArray(data) ? data.length : 0, removedObjects: paths.length }, 200);
});
