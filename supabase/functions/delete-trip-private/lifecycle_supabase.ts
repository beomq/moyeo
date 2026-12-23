import {
  createClient,
  type SupabaseClient,
} from "npm:@supabase/supabase-js@2.57.4";
import type { LifecycleStorage } from "./lifecycle_storage.ts";

export type { SupabaseClient };

export type LifecycleSupabaseConfig = {
  readonly url: string;
  readonly anonKey: string;
  readonly serviceRoleKey: string;
};

export class LifecycleConfigurationError extends Error {
  override readonly name = "LifecycleConfigurationError";

  constructor() {
    super("lifecycle_configuration_unavailable");
  }
}

export function readLifecycleSupabaseConfig(): LifecycleSupabaseConfig {
  const url = Deno.env.get("SUPABASE_URL");
  const anonKey = Deno.env.get("SUPABASE_ANON_KEY");
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
  if (
    url === undefined || anonKey === undefined || serviceRoleKey === undefined
  ) {
    throw new LifecycleConfigurationError();
  }
  return { url, anonKey, serviceRoleKey };
}

export function createSessionClient(
  config: LifecycleSupabaseConfig,
  accessToken: string,
): SupabaseClient {
  return createClient(config.url, config.anonKey, {
    auth: { autoRefreshToken: false, persistSession: false },
    global: { headers: { Authorization: `Bearer ${accessToken}` } },
  });
}

// One deadline for all I/O of a worker, not a fresh timeout per page.
// 08 grants a three-minute lease, longer than this entire execution window.
export function createServiceClient(
  config: LifecycleSupabaseConfig,
): SupabaseClient {
  const signal = AbortSignal.timeout(120_000);
  return createClient(config.url, config.serviceRoleKey, {
    auth: { autoRefreshToken: false, persistSession: false },
    global: {
      fetch: (...[url, options]: Parameters<typeof fetch>) =>
        fetch(url, { ...options, signal }),
    },
  });
}

export function createLifecycleStorage(
  client: SupabaseClient,
): LifecycleStorage {
  const bucket = client.storage.from("trip-assets");
  return {
    async list(prefix, options) {
      const result = await bucket.list(prefix, options);
      return {
        data: result.data === null ? null : result.data.map((entry) => ({
          name: entry.name,
          id: entry.id,
        })),
        error: result.error,
      };
    },
    async remove(paths) {
      const result = await bucket.remove([...paths]);
      return { error: result.error };
    },
  };
}
