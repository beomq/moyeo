import type { SupabaseClient } from "npm:@supabase/supabase-js@2.57.4";
import type { AccountErasurePort } from "./lifecycle_account_operation.ts";
import {
  createLifecycleStorage,
  createServiceClient,
  type LifecycleSupabaseConfig,
} from "./lifecycle_supabase.ts";
import {
  removeStoragePaths,
  removeStoragePrefixes,
  tripStoragePrefixes,
} from "./lifecycle_storage.ts";

const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/iu;
const storagePathPattern = /^[A-Za-z0-9][A-Za-z0-9._/-]*$/u;

type StorageReference =
  | { readonly kind: "stored"; readonly path: string }
  | { readonly kind: "non_storage" }
  | { readonly kind: "invalid" };

type PlaceStoragePrefix = {
  readonly id: string;
  readonly tripId: string;
};

function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function isUuid(value: unknown): value is string {
  return typeof value === "string" && uuidPattern.test(value);
}

async function retryCapabilityHash(value: string): Promise<string> {
  const digest = await crypto.subtle.digest(
    "SHA-256",
    new TextEncoder().encode(value),
  );
  return Array.from(
    new Uint8Array(digest),
    (byte) => byte.toString(16).padStart(2, "0"),
  ).join("");
}

function parseStorageReference(value: unknown): StorageReference {
  if (value === null || value === undefined) return { kind: "non_storage" };
  if (typeof value !== "string") return { kind: "invalid" };
  if (
    value.startsWith("http://") || value.startsWith("https://") ||
    value.startsWith("/")
  ) {
    return { kind: "non_storage" };
  }
  if (!storagePathPattern.test(value) || value.split("/").includes("..")) {
    return { kind: "invalid" };
  }
  return { kind: "stored", path: value };
}

function parsePathRows(
  data: unknown,
  fields: readonly string[],
): readonly string[] | null {
  if (!Array.isArray(data)) return null;
  const paths = new Set<string>();
  for (const value of data) {
    if (!isRecord(value)) return null;
    for (const field of fields) {
      const reference = parseStorageReference(value[field]);
      switch (reference.kind) {
        case "stored":
          paths.add(reference.path);
          break;
        case "non_storage":
          break;
        case "invalid":
          return null;
        default: {
          const exhaustive: never = reference;
          throw new TypeError(
            `unsupported_storage_reference:${String(exhaustive)}`,
          );
        }
      }
    }
  }
  return [...paths];
}

function parseIdRows(
  data: unknown,
  field = "id",
): readonly string[] | null {
  if (!Array.isArray(data)) return null;
  const ids: string[] = [];
  for (const value of data) {
    if (!isRecord(value) || !isUuid(value[field])) return null;
    ids.push(value[field] as string);
  }
  return ids;
}

function parsePlacePrefixes(
  data: unknown,
): readonly PlaceStoragePrefix[] | null {
  if (!Array.isArray(data)) return null;
  const prefixes: PlaceStoragePrefix[] = [];
  for (const value of data) {
    if (!isRecord(value) || !isUuid(value.id) || !isUuid(value.trip_id)) {
      return null;
    }
    prefixes.push({ id: value.id, tripId: value.trip_id });
  }
  return prefixes;
}

async function selectRows(
  client: SupabaseClient,
  table: string,
  columns: string,
  column: string,
  subjectId: string,
): Promise<unknown | null> {
  const result = await client.from(table).select(columns).eq(column, subjectId);
  return result.error === null ? result.data : null;
}

async function deleteRows(
  client: SupabaseClient,
  table: string,
  column: string,
  subjectId: string,
): Promise<boolean> {
  const result = await client.from(table).delete().eq(column, subjectId);
  return result.error === null;
}

async function removeSubjectStorage(
  client: SupabaseClient,
  subjectId: string,
): Promise<boolean> {
  const storage = createLifecycleStorage(client);
  const ownedObjects = await client.rpc("account_owned_storage_paths", {
    p_subject_id: subjectId,
  });
  const photoRows = await selectRows(
    client,
    "photos",
    "thumbnail_url,compressed_url,original_url",
    "uploaded_by",
    subjectId,
  );
  const receiptRows = await selectRows(
    client,
    "receipts",
    "image_url",
    "created_by",
    subjectId,
  );
  const shoppingRows = await selectRows(
    client,
    "shopping_items",
    "image_url",
    "created_by",
    subjectId,
  );
  const paths = [
    ownedObjects.error === null && Array.isArray(ownedObjects.data)
      ? parsePathRows(
        ownedObjects.data.map((path) => ({ name: path })),
        ["name"],
      )
      : null,
    parsePathRows(photoRows, [
      "thumbnail_url",
      "compressed_url",
      "original_url",
    ]),
    parsePathRows(receiptRows, ["image_url"]),
    parsePathRows(shoppingRows, ["image_url"]),
  ];
  if (paths.some((value) => value === null)) return false;
  const pathSet = new Set<string>();
  for (const pathGroup of paths) {
    if (pathGroup === null) return false;
    for (const path of pathGroup) pathSet.add(path);
  }
  const places = await selectRows(
    client,
    "places",
    "id,trip_id",
    "created_by",
    subjectId,
  );
  const placePrefixes = parsePlacePrefixes(places);
  if (placePrefixes === null) return false;
  const prefixes = [
    `avatars/${subjectId}`,
    ...placePrefixes.map((place) => `trips/${place.tripId}/places/${place.id}`),
  ];
  return (
    (await removeStoragePaths(storage, [...pathSet])) &&
    (await removeStoragePrefixes(storage, prefixes))
  );
}

async function deleteSubjectRows(
  client: SupabaseClient,
  subjectId: string,
): Promise<boolean> {
  const directRows = [
    ["expense_item_members", "user_id"],
    ["expense_participants", "user_id"],
    ["receipts", "created_by"],
    ["photos", "uploaded_by"],
    ["shopping_items", "created_by"],
    ["place_links", "created_by"],
    ["schedules", "created_by"],
    ["places", "created_by"],
    ["trip_invites", "created_by"],
    ["place_ratings", "user_id"],
    ["place_votes", "user_id"],
    ["schedule_votes", "user_id"],
    ["notifications", "user_id"],
    ["push_subscriptions", "user_id"],
    ["trip_members", "user_id"],
  ] as const;
  for (const [table, column] of directRows) {
    if (!(await deleteRows(client, table, column, subjectId))) return false;
  }
  const expenses = await client.rpc("reconcile_account_erasure_expenses", {
    p_subject_id: subjectId,
  });
  if (expenses.error !== null || expenses.data !== true) return false;
  const profile = await client.from("profiles").delete().eq("id", subjectId);
  return profile.error === null;
}

export function createSupabaseAccountErasurePort(
  config: LifecycleSupabaseConfig,
): AccountErasurePort {
  const service = createServiceClient(config);
  let ownedTripIds: readonly string[] = [];

  async function updateJob(
    jobId: string,
    status: "running" | "failed" | "completed",
  ): Promise<boolean> {
    const result = await service.rpc("write_account_erasure_status", {
      p_job_id: jobId,
      p_status: status,
    });
    return result.error === null && result.data === true;
  }

  return {
    async begin(command) {
      const capabilityHash = await retryCapabilityHash(command.retryCapability);
      const result = await service.rpc("request_account_erasure_service", {
        p_subject_id: command.subjectId,
        p_retry_capability_hash: capabilityHash,
      });
      return result.error === null && isUuid(result.data)
        ? { id: result.data }
        : null;
    },
    async markRunning(jobId) {
      return updateJob(jobId, "running");
    },
    async removeSubjectData(subjectId) {
      const trips = await service
        .from("trip_members")
        .select("trip_id")
        .eq("user_id", subjectId)
        .eq("status", "accepted")
        .eq("role", "owner");
      const parsedTripIds = trips.error === null
        ? parseIdRows(trips.data, "trip_id")
        : null;
      if (parsedTripIds === null) return false;
      ownedTripIds = parsedTripIds;
      const storage = createLifecycleStorage(service);
      for (const tripId of ownedTripIds) {
        if (
          !(await removeStoragePrefixes(storage, tripStoragePrefixes(tripId)))
        ) {
          return false;
        }
        const deleted = await service.from("trips").delete().eq("id", tripId);
        if (deleted.error !== null) return false;
      }
      return (
        (await removeSubjectStorage(service, subjectId)) &&
        (await deleteSubjectRows(service, subjectId))
      );
    },
    async drainSubjectQueues(subjectId) {
      const result = await service.rpc("drain_account_erasure_queues", {
        p_subject_id: subjectId,
        p_owned_trip_ids: [...ownedTripIds],
      });
      return result.error === null && result.data === true;
    },
    async hasQueueResidue(subjectId) {
      const result = await service.rpc("account_erasure_queue_residue", {
        p_subject_id: subjectId,
        p_owned_trip_ids: [...ownedTripIds],
      });
      return result.error !== null || result.data !== false;
    },
    async deleteAuthUser(subjectId) {
      const result = await service.auth.admin.deleteUser(subjectId);
      return result.error === null;
    },
    async markCompleted(jobId) {
      return updateJob(jobId, "completed");
    },
    async markFailed(jobId) {
      await updateJob(jobId, "failed");
    },
    async hasCompletedRetryCapability(retryCapability) {
      const capabilityHash = await retryCapabilityHash(retryCapability);
      const result = await service.rpc(
        "account_erasure_completed_by_capability",
        {
          p_retry_capability_hash: capabilityHash,
        },
      );
      return result.error === null && result.data === true;
    },
  };
}
