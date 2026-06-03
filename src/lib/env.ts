import { z } from "zod";

const publicSupabaseEnvSchema = z.object({
  NEXT_PUBLIC_SUPABASE_URL: z.string().url().optional(),
  NEXT_PUBLIC_SUPABASE_ANON_KEY: z.string().min(1).optional()
});

export type PublicSupabaseEnv = {
  readonly url: string;
  readonly anonKey: string;
};

export function readPublicSupabaseEnv(): PublicSupabaseEnv | null {
  const url = process.env['NEXT_PUBLIC_SUPABASE_URL'];
  const anonKey = process.env['NEXT_PUBLIC_SUPABASE_ANON_KEY'];

  if (url === undefined || anonKey === undefined || url === "" || anonKey === "") {
    return null;
  }
  return {
    url,
    anonKey
  };
}
