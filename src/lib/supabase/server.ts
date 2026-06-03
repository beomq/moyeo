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
      getAll() {
        return cookieStore.getAll();
      },
      setAll(cookiesToSet) {
        try {
          cookiesToSet.forEach(({ name, value, options }) =>
            cookieStore.set(name, value, options)
          );
        } catch {
          // Ignored if called from server component layout/page
        }
      }
    }
  });
}
