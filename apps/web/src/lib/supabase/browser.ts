"use client";

import { createBrowserClient } from "@supabase/ssr";
import { readPublicSupabaseEnv } from "@/lib/env";
import type { Database } from "./database";

export function createSupabaseBrowserClient() {
  const env = readPublicSupabaseEnv();
  if (env === null) {
    return null;
  }
  return createBrowserClient<Database>(env.url, env.anonKey);
}
