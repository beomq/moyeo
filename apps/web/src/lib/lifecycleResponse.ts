import { z } from "zod";

export const lifecycleCompletedResponseSchema = z
  .object({ status: z.literal("completed") })
  .strict();

export type LifecycleCompletedResponse = z.infer<typeof lifecycleCompletedResponseSchema>;

export function parseLifecycleCompletedResponse(response: unknown): LifecycleCompletedResponse {
  return lifecycleCompletedResponseSchema.parse(response);
}
