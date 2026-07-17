const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/iu;
const bearerPattern = /^Bearer ([A-Za-z0-9._~-]+)$/u;

export type TripDeletionRequest = {
  readonly kind: "delete_trip";
  readonly tripId: string;
  readonly idempotencyKey: string;
};

export type AccountErasureRequest = {
  readonly kind: "erase_account";
};

export type LifecycleRequest = TripDeletionRequest | AccountErasureRequest;

export type TripDeletionCommand = TripDeletionRequest & {
  readonly accessToken: string;
  readonly requesterId: string;
};

export type AccountErasureCommand = {
  readonly subjectId: string;
  readonly retryCapability: string;
};

export type LifecycleOutcome =
  | { readonly kind: "completed" }
  | { readonly kind: "denied" }
  | { readonly kind: "failed" };

export interface PrivateLifecycleService {
  authenticate(accessToken: string): Promise<string | null>;
  deleteTrip(command: TripDeletionCommand): Promise<LifecycleOutcome>;
  eraseAccount(command: AccountErasureCommand): Promise<LifecycleOutcome>;
  resumeAccountErasure(retryCapability: string): Promise<LifecycleOutcome>;
}

function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function hasExactKeys(
  value: Readonly<Record<string, unknown>>,
  keys: readonly string[],
): boolean {
  const valueKeys = Object.keys(value);
  return (
    valueKeys.length === keys.length &&
    keys.every((key) => Object.hasOwn(value, key))
  );
}

export function isUuid(value: unknown): value is string {
  return typeof value === "string" && uuidPattern.test(value);
}

export function parseLifecycleRequest(value: unknown): LifecycleRequest | null {
  if (!isRecord(value) || typeof value.action !== "string") return null;
  switch (value.action) {
    case "delete_trip":
      return hasExactKeys(value, ["action", "tripId", "idempotencyKey"]) &&
          isUuid(value.tripId) &&
          isUuid(value.idempotencyKey)
        ? {
          kind: "delete_trip",
          tripId: value.tripId,
          idempotencyKey: value.idempotencyKey,
        }
        : null;
    case "erase_account":
      return hasExactKeys(value, ["action"]) ? { kind: "erase_account" } : null;
    default:
      return null;
  }
}

export function bearerToken(request: Request): string | null {
  return request.headers.get("authorization")?.match(bearerPattern)?.[1] ??
    null;
}
