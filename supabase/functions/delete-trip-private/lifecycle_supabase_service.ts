import type {
  AccountErasureCommand,
  PrivateLifecycleService,
  TripDeletionCommand,
} from "./lifecycle_contract.ts";
import { isUuid } from "./lifecycle_contract.ts";
import {
  resumeAccountErasure,
  runAccountErasure,
} from "./lifecycle_account_operation.ts";
import { createSupabaseAccountErasurePort } from "./lifecycle_account_supabase.ts";
import {
  createSessionClient,
  readLifecycleSupabaseConfig,
} from "./lifecycle_supabase.ts";
import { runTripDeletion } from "./lifecycle_trip_operation.ts";
import { createSupabaseTripDeletionPort } from "./lifecycle_trip_supabase.ts";

export function createSupabaseLifecycleService(): PrivateLifecycleService {
  const config = readLifecycleSupabaseConfig();
  return {
    async authenticate(accessToken) {
      const session = createSessionClient(config, accessToken);
      const { data, error } = await session.auth.getUser();
      return error === null && data.user !== null && isUuid(data.user.id)
        ? data.user.id
        : null;
    },
    async deleteTrip(command: TripDeletionCommand) {
      return runTripDeletion(createSupabaseTripDeletionPort(config), command);
    },
    async eraseAccount(command: AccountErasureCommand) {
      return runAccountErasure(
        createSupabaseAccountErasurePort(config),
        command,
      );
    },
    async resumeAccountErasure(retryCapability) {
      return resumeAccountErasure(
        createSupabaseAccountErasurePort(config),
        retryCapability,
      );
    },
  };
}
