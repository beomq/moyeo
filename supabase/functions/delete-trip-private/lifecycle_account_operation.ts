import type {
  AccountErasureCommand,
  LifecycleOutcome,
} from "./lifecycle_contract.ts";

export type AccountErasureJob = {
  readonly id: string;
};

export interface AccountErasurePort {
  begin(command: AccountErasureCommand): Promise<AccountErasureJob | null>;
  markRunning(jobId: string): Promise<boolean>;
  removeSubjectData(subjectId: string): Promise<boolean>;
  drainSubjectQueues(subjectId: string): Promise<boolean>;
  hasQueueResidue(subjectId: string): Promise<boolean>;
  deleteAuthUser(subjectId: string): Promise<boolean>;
  markCompleted(jobId: string): Promise<boolean>;
  markFailed(jobId: string): Promise<void>;
  hasCompletedRetryCapability(retryCapability: string): Promise<boolean>;
}

async function failed(
  port: AccountErasurePort,
  jobId: string,
): Promise<LifecycleOutcome> {
  await port.markFailed(jobId);
  return { kind: "failed" };
}

export async function runAccountErasure(
  port: AccountErasurePort,
  command: AccountErasureCommand,
): Promise<LifecycleOutcome> {
  const job = await port.begin(command);
  if (job === null) return { kind: "failed" };
  // A duplicate caller that did not acquire the lease must not fail its owner.
  if (!(await port.markRunning(job.id))) return { kind: "failed" };
  if (!(await port.removeSubjectData(command.subjectId))) {
    return failed(port, job.id);
  }
  if (!(await port.drainSubjectQueues(command.subjectId))) {
    return failed(port, job.id);
  }
  if (await port.hasQueueResidue(command.subjectId)) {
    return failed(port, job.id);
  }
  if (!(await port.deleteAuthUser(command.subjectId))) {
    return failed(port, job.id);
  }
  if (!(await port.markCompleted(job.id))) return { kind: "failed" };
  return { kind: "completed" };
}

export async function resumeAccountErasure(
  port: AccountErasurePort,
  retryCapability: string,
): Promise<LifecycleOutcome> {
  return await port.hasCompletedRetryCapability(retryCapability)
    ? { kind: "completed" }
    : { kind: "denied" };
}
