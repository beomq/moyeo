import type { TripDeletionCommand } from "./lifecycle_contract.ts";
import {
  createLifecycleStorage,
  createServiceClient,
  createSessionClient,
  type LifecycleSupabaseConfig,
} from "./lifecycle_supabase.ts";
import {
  removeStoragePrefixes,
  tripStoragePrefixes,
} from "./lifecycle_storage.ts";
import {
  parseTripDeletionJobStatus,
  type TripDeletionJob,
  type TripDeletionJobStatus,
  type TripDeletionPort,
} from "./lifecycle_trip_operation.ts";

const uuidPattern =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/iu;

function isUuid(value: unknown): value is string {
  return typeof value === "string" && uuidPattern.test(value);
}

function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function claimedJob(data: unknown): TripDeletionJob | null {
  if (!Array.isArray(data) || data.length !== 1) return null;
  const value = data[0];
  if (
    !isRecord(value) ||
    !isUuid(value.job_id) ||
    typeof value.claimed !== "boolean"
  ) {
    return null;
  }
  const status = parseTripDeletionJobStatus(value.status);
  return status === null
    ? null
    : { id: value.job_id, status, claimed: value.claimed };
}

export function createSupabaseTripDeletionPort(
  config: LifecycleSupabaseConfig,
): TripDeletionPort {
  const service = createServiceClient(config);
  const storage = createLifecycleStorage(service);

  async function updateStatus(
    jobId: string,
    status: TripDeletionJobStatus,
  ): Promise<boolean> {
    const result = await service.rpc("write_trip_deletion_status", {
      p_job_id: jobId,
      p_status: status,
    });
    return result.error === null && result.data === true;
  }

  return {
    async begin(command: TripDeletionCommand): Promise<TripDeletionJob | null> {
      const session = createSessionClient(config, command.accessToken);
      const requested = await session.rpc("claim_trip_deletion", {
        p_trip_id: command.tripId,
        p_idempotency_key: command.idempotencyKey,
      });
      return requested.error === null ? claimedJob(requested.data) : null;
    },
    async readStatus(jobId, command) {
      const statusResult = await service.rpc("read_trip_deletion_status", {
        p_job_id: jobId,
        p_trip_id: command.tripId,
        p_requested_by: command.requesterId,
        p_idempotency_key: command.idempotencyKey,
      });
      const status = statusResult.error === null
        ? parseTripDeletionJobStatus(statusResult.data)
        : null;
      return status;
    },
    async removeStorage(tripId) {
      return removeStoragePrefixes(storage, tripStoragePrefixes(tripId));
    },
    async deleteTripRow(tripId) {
      const result = await service.from("trips").delete().eq("id", tripId);
      return result.error === null;
    },
    async markCompleted(jobId) {
      return updateStatus(jobId, "completed");
    },
    async markFailed(jobId) {
      await updateStatus(jobId, "failed");
    },
  };
}
