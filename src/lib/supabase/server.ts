import { createServerClient } from "@supabase/ssr";
import { createClient } from "@supabase/supabase-js";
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
      setAll(cookiesToSet: any) {
        try {
          cookiesToSet.forEach(({ name, value, options }: any) =>
            cookieStore.set(name, value, options)
          );
        } catch {
          // Ignored if called from server component layout/page
        }
      }
    },
    global: {
      fetch: (url: any, options: any) => {
        return fetch(url, {
          ...options,
          cache: "no-store"
        });
      }
    }
  } as any);
}

export function createSupabaseAdminClient() {
  const url = process.env['NEXT_PUBLIC_SUPABASE_URL'];
  const serviceKey = process.env['SUPABASE_SERVICE_ROLE_KEY'];
  if (!url || !serviceKey) {
    console.warn("Supabase Admin credentials are missing in server environment variables.");
    return null;
  }
  return createClient<Database>(url, serviceKey, {
    auth: {
      persistSession: false,
      autoRefreshToken: false
    }
  });
}
