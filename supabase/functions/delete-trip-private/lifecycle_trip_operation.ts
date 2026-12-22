import type {
  LifecycleOutcome,
  TripDeletionCommand,
} from "./lifecycle_contract.ts";

const jobStatuses = ["pending", "running", "completed", "failed"] as const;
export type TripDeletionJobStatus = (typeof jobStatuses)[number];

export type TripDeletionJob = {
  readonly id: string;
  readonly status: TripDeletionJobStatus;
  readonly claimed: boolean;
  readonly attempt: number;
};

export interface TripDeletionPort {
  begin(command: TripDeletionCommand): Promise<TripDeletionJob | null>;
  readStatus(
    jobId: string,
    command: TripDeletionCommand,
  ): Promise<TripDeletionJobStatus | null>;
  removeStorage(tripId: string, job: TripDeletionJob): Promise<boolean>;
  deleteTripRow(tripId: string, job: TripDeletionJob): Promise<boolean>;
  markCompleted(tripId: string, job: TripDeletionJob): Promise<boolean>;
  markFailed(tripId: string, job: TripDeletionJob): Promise<void>;
}

const runningWaitAttempts = 200;
const runningWaitDelayMs = 25;

async function waitForRunningJob(
  port: TripDeletionPort,
  jobId: string,
  command: TripDeletionCommand,
): Promise<LifecycleOutcome> {
  for (let attempt = 0; attempt < runningWaitAttempts; attempt += 1) {
    const status = await port.readStatus(jobId, command);
    if (status === "completed") return { kind: "completed" };
    if (status === "failed" || status === null) return { kind: "failed" };
    await new Promise<void>((resolve) =>
      setTimeout(resolve, runningWaitDelayMs)
    );
  }
  return { kind: "failed" };
}

export async function runTripDeletion(
  port: TripDeletionPort,
  command: TripDeletionCommand,
): Promise<LifecycleOutcome> {
  const job = await port.begin(command);
  if (job === null) return { kind: "denied" };
  if (job.status === "completed") return { kind: "completed" };
  if (!job.claimed) return waitForRunningJob(port, job.id, command);
  if (!(await port.removeStorage(command.tripId, job)) ||
    !(await port.deleteTripRow(command.tripId, job))) {
    await port.markFailed(command.tripId, job);
    return { kind: "failed" };
  }
  if (!(await port.markCompleted(command.tripId, job))) {
    return (await port.readStatus(job.id, command)) === "completed"
      ? { kind: "completed" }
      : { kind: "failed" };
  }
  return { kind: "completed" };
}

export function parseTripDeletionJobStatus(
  value: unknown,
): TripDeletionJobStatus | null {
  switch (value) {
    case "pending":
    case "running":
    case "completed":
    case "failed":
      return value;
    default:
      return null;
  }
}
