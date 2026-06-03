import { createServerClient } from "@supabase/ssr";
import { cookies } from "next/headers";
import { readPublicSupabaseEnv } from "@/lib/env";
import type { Database } from "./database";

export async function createSupabaseServerClient() {
  const env = readPublicSupabaseEnv();
  if (env === null) {
    return null;
  }
  const cookieStore = await cookies();
  return createServerClient<Database>(env.url, env.anonKey, {
    cookies: {
      getAll: () => cookieStore.getAll()
    }
  });
}
