import { z } from "zod";
import {
  expenseVisibilitySchema,
  settlementScopeSchema,
} from "@/lib/expensePrivacy";
import {
  tripIdSchema,
  viewerIdSchema,
} from "@/lib/workspaceIdentity";
import type { TripWorkspace } from "@/data/tripRepository";
import type { Photo } from "@/lib/types";
import {
  mapPhotoResponse,
  mapWorkspaceResponse,
} from "@/data/workspaceResponseMapper";

const tripSchema = z.object({
  id: tripIdSchema,
  title: z.string(),
  startDate: z.string(),
  endDate: z.string(),
  description: z.string(),
  baseCurrency: z.string(),
  gphotosAlbumUrl: z.string().optional(),
});
const memberSchema = z.object({
  id: viewerIdSchema,
  name: z.string(),
  avatarUrl: z.string().optional(),
  role: z.enum(["owner", "editor", "viewer"]),
  status: z.enum(["accepted", "pending"]),
  uploadCount: z.number().int(),
});
const placeSchema = z.object({
  id: z.string().uuid(),
  tripId: tripIdSchema,
  name: z.string(),
  address: z.string(),
  lat: z.number(),
  lng: z.number(),
  category: z.enum([
    "airport",
    "accommodation",
    "restaurant",
    "cafe",
    "landmark",
    "shopping",
    "transport",
    "etc",
  ]),
  memo: z.string(),
  review: z.string(),
  isWishlist: z.boolean(),
});
const scheduleSchema = z.object({
  id: z.string().uuid(),
  tripId: tripIdSchema,
  placeId: z.string().uuid().optional(),
  title: z.string(),
  description: z.string(),
  startAt: z.string().nullable().optional(),
  endAt: z.string().nullable().optional(),
  sortOrder: z.number().int(),
  createdBy: viewerIdSchema,
  status: z.enum(["confirmed", "wishlist"]),
});
const memoMetadataSchema = z.discriminatedUnion("kind", [
  z.object({
    kind: z.literal("structured"),
    serialized: z.string(),
    note: z.string(),
    fields: z.record(z.string(), z.unknown()),
    payerType: z.enum(["individual", "shared"]),
    usageType: z.enum(["shared", "individual", "private"]).nullable(),
    paymentType: z
      .enum(["personal", "individual", "shared", "common", "private"])
      .nullable(),
    payMethod: z.enum(["cash", "card"]),
    isDeposit: z.boolean(),
    isRequest: z.boolean(),
  }),
  z.object({
    kind: z.literal("plain"),
    serialized: z.string(),
    note: z.string(),
    payerType: z.literal("individual"),
    usageType: z.null(),
    paymentType: z.null(),
    payMethod: z.literal("card"),
    isDeposit: z.literal(false),
    isRequest: z.literal(false),
  }),
]);
const expenseSchema = z.object({
  id: z.string().uuid(),
  tripId: tripIdSchema,
  scheduleId: z.string().uuid().optional(),
  title: z.string(),
  totalAmount: z.number(),
  currency: z.string(),
  fxRate: z.number(),
  amountBase: z.number(),
  paidBy: viewerIdSchema,
  createdBy: viewerIdSchema,
  visibility: expenseVisibilitySchema,
  settlementScope: settlementScopeSchema,
  splitType: z.enum(["equal", "item"]),
  settlementStatus: z.enum(["unsplit", "unsettled", "settled"]).optional(),
  expenseDate: z.string(),
  participants: z.array(
    z.object({
      userId: viewerIdSchema,
      amount: z.number(),
      isSettled: z.boolean(),
    }),
  ),
  memo: z.string().optional(),
  memoMetadata: memoMetadataSchema,
  payerType: z.enum(["shared", "individual"]).optional(),
  usageType: z.enum(["shared", "individual"]).optional(),
  payMethod: z.enum(["cash", "card"]).optional(),
  isDeposit: z.boolean().optional(),
});

export const photoSchema = z.object({
  id: z.string().uuid(),
  tripId: tripIdSchema,
  placeId: z.string().uuid().optional(),
  scheduleId: z.string().uuid().optional(),
  uploadedBy: viewerIdSchema,
  thumbnailUrl: z.string(),
  compressedUrl: z.string(),
  originalUrl: z.string().optional(),
  originalExpiresAt: z.string().optional(),
  takenAt: z.string(),
  fileSize: z.number(),
});
export type ParsedPhoto = z.infer<typeof photoSchema>;
const scheduleVoteSchema = z.object({
  id: z.string().uuid(),
  tripId: tripIdSchema,
  scheduleId: z.string().uuid(),
  userId: viewerIdSchema,
  vote: z.boolean(),
  createdAt: z.string(),
});

const tripWorkspaceSchema = z.object({
  source: z.literal("supabase"),
  viewerId: viewerIdSchema,
  trip: tripSchema,
  members: z.array(memberSchema),
  places: z.array(placeSchema),
  schedules: z.array(scheduleSchema),
  expenses: z.array(expenseSchema),
  photos: z.array(photoSchema),
  scheduleVotes: z.array(scheduleVoteSchema),
});
export type ParsedTripWorkspace = z.infer<typeof tripWorkspaceSchema>;
const workspaceResponseSchema = z
  .object({ viewerId: viewerIdSchema, workspace: tripWorkspaceSchema.nullable() })
  .strict();
const photoResponseSchema = z
  .object({ viewerId: viewerIdSchema, photos: z.array(photoSchema) })
  .strict();

export class WorkspacePayloadError extends Error {
  constructor(readonly code: "invalid_payload" | "viewer_mismatch") {
    super(code === "viewer_mismatch" ? "workspace viewer mismatch" : "invalid workspace payload");
    this.name = "WorkspacePayloadError";
  }
}

export function parseWorkspaceResponse(
  payload: unknown,
  expectedViewerId: z.infer<typeof viewerIdSchema>,
): TripWorkspace | null {
  const parsed = workspaceResponseSchema.safeParse(payload);
  if (!parsed.success) {
    throw new WorkspacePayloadError("invalid_payload");
  }
  if (
    parsed.data.viewerId !== expectedViewerId ||
    parsed.data.workspace?.viewerId !== expectedViewerId
  ) {
    throw new WorkspacePayloadError("viewer_mismatch");
  }
  return parsed.data.workspace === null
    ? null
    : mapWorkspaceResponse(parsed.data.workspace);
}

export function parsePhotoResponse(
  payload: unknown,
  expectedViewerId: z.infer<typeof viewerIdSchema>,
): readonly Photo[] {
  const parsed = photoResponseSchema.safeParse(payload);
  if (!parsed.success) {
    throw new WorkspacePayloadError("invalid_payload");
  }
  if (parsed.data.viewerId !== expectedViewerId) {
    throw new WorkspacePayloadError("viewer_mismatch");
  }
  return mapPhotoResponse(parsed.data.photos);
}
