import { z } from "zod";
import {
  tripIdSchema,
  viewerIdSchema,
} from "@/lib/workspaceIdentity";

const viewerScopedTripRouteSchema = z
  .object({
    authenticatedViewerId: viewerIdSchema,
    routeParams: z.object({ tripId: tripIdSchema }).strict(),
    payloadViewerId: viewerIdSchema,
  })
  .strict();

export type ViewerScopedTripRequest = {
  readonly viewerId: z.infer<typeof viewerIdSchema>;
  readonly tripId: z.infer<typeof tripIdSchema>;
};

export type ViewerScopedTripRouteResult =
  | { readonly kind: "authorized"; readonly request: ViewerScopedTripRequest }
  | { readonly kind: "denied" };

export function validateViewerScopedTripRoute(
  input: unknown,
): ViewerScopedTripRouteResult {
  const parsed = viewerScopedTripRouteSchema.safeParse(input);
  if (!parsed.success) {
    return { kind: "denied" };
  }
  if (parsed.data.authenticatedViewerId !== parsed.data.payloadViewerId) {
    return { kind: "denied" };
  }
  return {
    kind: "authorized",
    request: {
      viewerId: parsed.data.authenticatedViewerId,
      tripId: parsed.data.routeParams.tripId,
    },
  };
}
