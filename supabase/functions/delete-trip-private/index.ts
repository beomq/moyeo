import { resolveDeleteTripEdgePort } from "./edge_server_options.ts";
import { createPrivateLifecycleHandler } from "./lifecycle_handler.ts";
import { createSupabaseLifecycleService } from "./lifecycle_supabase_service.ts";

const environment: ReadonlyMap<string, string> = new Map(Object.entries(Deno.env.toObject()));

Deno.serve(
  {
    ...(new URL(environment.get("SUPABASE_URL") ?? "http://localhost").hostname === "127.0.0.1"
      ? { hostname: "127.0.0.1" } : {}),
    port: resolveDeleteTripEdgePort(environment),
  },
  createPrivateLifecycleHandler(createSupabaseLifecycleService()),
);
