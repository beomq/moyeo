import { resolveDeleteTripEdgePort } from "./edge_server_options.ts";
import { createPrivateLifecycleHandler } from "./lifecycle_handler.ts";
import { createSupabaseLifecycleService } from "./lifecycle_supabase_service.ts";

Deno.serve(
  {
    port: resolveDeleteTripEdgePort(
      new Map(Object.entries(Deno.env.toObject())),
    ),
  },
  createPrivateLifecycleHandler(createSupabaseLifecycleService()),
);
