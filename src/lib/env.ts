import { z } from "zod";

const publicSupabaseEnvSchema = z.object({
  NEXT_PUBLIC_SUPABASE_URL: z.string().url().optional(),
  NEXT_PUBLIC_SUPABASE_ANON_KEY: z.string().min(1).optional()
});

export type PublicSupabaseEnv = {
  readonly url: string;
  readonly anonKey: string;
};

export function readPublicSupabaseEnv(source: NodeJS.ProcessEnv = process.env): PublicSupabaseEnv | null {
  const parsed = publicSupabaseEnvSchema.parse(source);
  if (parsed.NEXT_PUBLIC_SUPABASE_URL === undefined || parsed.NEXT_PUBLIC_SUPABASE_ANON_KEY === undefined) {
    return null;
  }
  return {
    url: parsed.NEXT_PUBLIC_SUPABASE_URL,
    anonKey: parsed.NEXT_PUBLIC_SUPABASE_ANON_KEY
  };
}
