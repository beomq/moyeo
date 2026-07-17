import { z } from "zod";
import { placeCategories } from "./constants";

const dateSchema = z.string().regex(/^\d{4}-\d{2}-\d{2}$/u);
const dateTimeSchema = z.string().min(1);
const optionalTextSchema = z.string().transform((value) => value.trim()).optional();

const tripFormSchema = z.object({
  title: z.string().trim().min(1),
  startDate: dateSchema,
  endDate: dateSchema,
  description: optionalTextSchema,
  baseCurrency: z.string().trim().length(3).transform((value) => value.toUpperCase()),
  gphotosAlbumUrl: z.string().url().optional()
});

const placeFormSchema = z.object({
  tripId: z.string().min(1),
  name: z.string().trim().min(1),
  address: optionalTextSchema,
  lat: z.coerce.number().min(-90).max(90),
  lng: z.coerce.number().min(-180).max(180),
  category: z.enum(placeCategories),
  memo: optionalTextSchema,
  review: optionalTextSchema
});

const scheduleFormSchema = z.object({
  tripId: z.string().min(1),
  placeId: z.string().optional(),
  title: z.string().trim().min(1),
  description: optionalTextSchema,
  startAt: dateTimeSchema,
  endAt: z.string().optional(),
  sortOrder: z.coerce.number()
});

const deleteEntityFormSchema = z.object({
  tripId: z.string().min(1),
  id: z.string().min(1)
});

const tripDeletionFormSchema = z.object({
  tripId: z.string().uuid()
});

const inviteFormSchema = z.object({
  tripId: z.string().min(1),
  email: z.string().email().optional(),
  expiresInDays: z.coerce.number().int().min(1).max(30),
  maxUses: z.coerce.number().int().min(1).max(100),
  role: z.enum(["editor", "viewer"]).default("editor")
});

const equalExpenseFormSchema = z.object({
  tripId: z.string().min(1),
  title: z.string().trim().min(1),
  totalAmount: z.coerce.number().positive(),
  currency: z.string().trim().length(3).transform((value) => value.toUpperCase()),
  fxRate: z.coerce.number().positive(),
  expenseDate: dateSchema,
  participantIds: z.array(z.string().min(1)),
  memo: optionalTextSchema
});

const wishlistScheduleVoteFormSchema = z.object({
  tripId: z.string().min(1),
  scheduleId: z.string().min(1),
  vote: z.enum(["true", "false"]).transform((value) => value === "true")
});

const wishlistScheduleTargetFormSchema = z.object({
  tripId: z.string().min(1),
  scheduleId: z.string().min(1)
});

const wishlistScheduleConfirmFormSchema = z.object({
  tripId: z.string().min(1),
  scheduleId: z.string().min(1),
  date: dateSchema,
  time: z
    .string()
    .trim()
    .regex(/^\d{2}:\d{2}$/u)
    .optional()
});

export type TripFormInput = z.infer<typeof tripFormSchema>;
export type PlaceFormInput = z.infer<typeof placeFormSchema>;
export type ScheduleFormInput = z.infer<typeof scheduleFormSchema>;
export type DeleteEntityFormInput = z.infer<typeof deleteEntityFormSchema>;
export type TripDeletionFormInput = z.infer<typeof tripDeletionFormSchema>;
export type InviteFormInput = z.infer<typeof inviteFormSchema>;
export type EqualExpenseFormInput = z.infer<typeof equalExpenseFormSchema>;
export type WishlistScheduleVoteFormInput = z.infer<typeof wishlistScheduleVoteFormSchema>;
export type WishlistScheduleTargetFormInput = z.infer<typeof wishlistScheduleTargetFormSchema>;
export type WishlistScheduleConfirmFormInput = z.infer<typeof wishlistScheduleConfirmFormSchema>;

function optionalString(formData: FormData, key: string): string | undefined {
  const value = formData.get(key);
  if (typeof value !== "string") {
    return undefined;
  }
  const trimmed = value.trim();
  return trimmed.length === 0 ? undefined : trimmed;
}

function requiredString(formData: FormData, key: string): string {
  return optionalString(formData, key) ?? "";
}

export function parseTripFormData(formData: FormData): TripFormInput {
  return tripFormSchema.parse({
    title: requiredString(formData, "title"),
    startDate: requiredString(formData, "startDate"),
    endDate: requiredString(formData, "endDate"),
    description: optionalString(formData, "description"),
    baseCurrency: requiredString(formData, "baseCurrency"),
    gphotosAlbumUrl: optionalString(formData, "gphotosAlbumUrl")
  });
}

export function parsePlaceFormData(formData: FormData): PlaceFormInput {
  return placeFormSchema.parse({
    tripId: requiredString(formData, "tripId"),
    name: requiredString(formData, "name"),
    address: optionalString(formData, "address"),
    lat: requiredString(formData, "lat"),
    lng: requiredString(formData, "lng"),
    category: requiredString(formData, "category"),
    memo: optionalString(formData, "memo"),
    review: optionalString(formData, "review")
  });
}

export function parseScheduleFormData(formData: FormData): ScheduleFormInput {
  return scheduleFormSchema.parse({
    tripId: requiredString(formData, "tripId"),
    placeId: optionalString(formData, "placeId"),
    title: requiredString(formData, "title"),
    description: optionalString(formData, "description"),
    startAt: requiredString(formData, "startAt"),
    endAt: optionalString(formData, "endAt"),
    sortOrder: requiredString(formData, "sortOrder")
  });
}

export function parseDeleteEntityFormData(formData: FormData): DeleteEntityFormInput {
  return deleteEntityFormSchema.parse({
    tripId: requiredString(formData, "tripId"),
    id: requiredString(formData, "id")
  });
}

export function parseTripDeletionFormData(formData: FormData): TripDeletionFormInput {
  return tripDeletionFormSchema.parse({
    tripId: requiredString(formData, "tripId")
  });
}

export function parseInviteFormData(formData: FormData): InviteFormInput {
  return inviteFormSchema.parse({
    tripId: requiredString(formData, "tripId"),
    email: optionalString(formData, "email"),
    expiresInDays: requiredString(formData, "expiresInDays"),
    maxUses: requiredString(formData, "maxUses"),
    role: formData.get("role") as string || "editor"
  });
}

export function parseEqualExpenseFormData(formData: FormData): EqualExpenseFormInput {
  return equalExpenseFormSchema.parse({
    tripId: requiredString(formData, "tripId"),
    title: requiredString(formData, "title"),
    totalAmount: requiredString(formData, "totalAmount"),
    currency: requiredString(formData, "currency"),
    fxRate: requiredString(formData, "fxRate"),
    expenseDate: requiredString(formData, "expenseDate"),
    participantIds: formData.getAll("participantIds").filter((value): value is string => typeof value === "string"),
    memo: optionalString(formData, "memo")
  });
}

export function parseWishlistScheduleVoteFormData(formData: FormData): WishlistScheduleVoteFormInput {
  return wishlistScheduleVoteFormSchema.parse({
    tripId: requiredString(formData, "tripId"),
    scheduleId: requiredString(formData, "scheduleId"),
    vote: requiredString(formData, "vote")
  });
}

export function parseWishlistScheduleTargetFormData(formData: FormData): WishlistScheduleTargetFormInput {
  return wishlistScheduleTargetFormSchema.parse({
    tripId: requiredString(formData, "tripId"),
    scheduleId: requiredString(formData, "scheduleId")
  });
}

export function parseWishlistScheduleConfirmFormData(formData: FormData): WishlistScheduleConfirmFormInput {
  return wishlistScheduleConfirmFormSchema.parse({
    tripId: requiredString(formData, "tripId"),
    scheduleId: requiredString(formData, "scheduleId"),
    date: requiredString(formData, "date"),
    time: optionalString(formData, "time")
  });
}
