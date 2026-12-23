import { isUuid, type TripDeletionCommand } from "./lifecycle_contract.ts";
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
  type TripDeletionPort,
} from "./lifecycle_trip_operation.ts";

function isRecord(value: unknown): value is Readonly<Record<string, unknown>> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function claimedJob(data: unknown): TripDeletionJob | null {
  if (!Array.isArray(data) || data.length !== 1) return null;
  const value = data[0];
  if (
    !isRecord(value) ||
    !isUuid(value.job_id) ||
    typeof value.claimed !== "boolean" ||
    typeof value.attempt !== "number" || !Number.isSafeInteger(value.attempt) ||
    value.attempt < 0
  ) {
    return null;
  }
  const status = parseTripDeletionJobStatus(value.status);
  return status === null || (value.claimed && (status !== "running" || value.attempt < 1))
    ? null
    : { id: value.job_id, status, claimed: value.claimed, attempt: value.attempt };
}

export function createSupabaseTripDeletionPort(
  config: LifecycleSupabaseConfig,
): TripDeletionPort {
  const service = createServiceClient(config);
  const storage = createLifecycleStorage(service);

  async function step(
    tripId: string,
    job: TripDeletionJob,
    action: "renew" | "delete" | "completed" | "failed",
  ): Promise<boolean> {
    const result = await service.rpc("trip_deletion_step", {
      p_job_id: job.id,
      p_trip_id: tripId,
      p_attempt: job.attempt,
      p_action: action,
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
    removeStorage(tripId, job) {
      return removeStoragePrefixes(storage, tripStoragePrefixes(tripId.toLowerCase()),
        () => step(tripId, job, "renew"));
    },
    deleteTripRow(tripId, job) {
      return step(tripId, job, "delete");
    },
    markCompleted(tripId, job) {
      return step(tripId, job, "completed");
    },
    async markFailed(tripId, job) {
      await step(tripId, job, "failed");
    },
  };
}
