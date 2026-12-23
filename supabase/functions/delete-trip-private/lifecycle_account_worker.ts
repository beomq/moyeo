import { isUuid } from "./lifecycle_contract.ts";
import { removeStoragePrefixes, tripStoragePrefixes } from "./lifecycle_storage.ts";
import { createLifecycleStorage, type SupabaseClient } from "./lifecycle_supabase.ts";

// One port per HTTP request. Only the successful claim supplies the fence.
export function accountWorker(service: SupabaseClient) {
  let subject: string;
  let id: string;
  let attempt = 0;
  const ownedTripIds: string[] = [];
  const storage = createLifecycleStorage(service);

  async function tripStep(tripId: string, action: "owned_renew" | "owned_delete") {
    const result = await service.rpc("trip_deletion_step", {
      p_job_id: id, p_attempt: attempt, p_trip_id: tripId, p_action: action,
    });
    return result.error === null && result.data === true;
  }
  return {
    ownedTripIds,
    bind(jobId: string, subjectId: string) {
      id = jobId;
      subject = subjectId;
    },
    async step(jobId: string, action: "claim" | "failed" | "completed") {
      if (jobId !== id) return false;
      const result = await service.rpc("account_erasure_step", {
        p_job_id: id, p_subject_id: subject, p_attempt: attempt, p_action: action,
      });
      if (result.error !== null || typeof result.data !== "number" ||
        !Number.isSafeInteger(result.data) || result.data < 1) return false;
      if (action === "claim") attempt = result.data;
      return result.data === attempt;
    },
    async removeOwnedTrips(subjectId: string): Promise<boolean> {
      if (subjectId !== subject || attempt === 0) return false;
      for (;;) {
        const trips = await service.from("trip_members").select("trip_id")
          .eq("user_id", subject).eq("status", "accepted").eq("role", "owner")
          .order("trip_id").limit(100);
        if (trips.error !== null || !Array.isArray(trips.data)) return false;
        if (!trips.data.length) return true;
        for (const { trip_id: tripId } of trips.data) {
          if (!isUuid(tripId) || !(await removeStoragePrefixes(storage,
            tripStoragePrefixes(tripId), () => tripStep(tripId, "owned_renew"))) ||
            !(await tripStep(tripId, "owned_delete"))) return false;
          ownedTripIds.push(tripId);
        }
      }
    },
  };
}
