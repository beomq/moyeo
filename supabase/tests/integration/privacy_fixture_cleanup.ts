import type { SupabaseClient } from "../../../apps/web/node_modules/@supabase/supabase-js/dist/index.mjs";
import {
	type RunMarker,
	removeRunMarker,
	removeSyntheticUser,
} from "./privacy_cleanup_support";
import {
	countLocalRunResources,
	type LocalRunResources,
	removePrivateRunRows,
} from "./privacy_resource_cleanup";

export type PrivacyFixtureCleanupState = {
	readonly admin: SupabaseClient | undefined;
	readonly signedInClients: readonly (SupabaseClient | undefined)[];
	readonly resources: LocalRunResources;
	readonly primaryTripId: string | undefined;
	readonly extraTripIds: readonly string[];
	readonly runMarker: RunMarker | undefined;
};

export async function cleanupPrivacyFixture(
	state: PrivacyFixtureCleanupState,
): Promise<number> {
	let errorCount = removePrivateRunRows(state.resources) ? 0 : 1;
	if (state.admin !== undefined && state.resources.objectPaths.length > 0) {
		const result = await state.admin.storage
			.from("trip-assets")
			.remove([...state.resources.objectPaths]);
		errorCount += result.error === null ? 0 : 1;
	}
	if (state.admin !== undefined && state.primaryTripId !== undefined) {
		const result = await state.admin
			.from("trips")
			.delete()
			.eq("id", state.primaryTripId);
		errorCount += result.error === null ? 0 : 1;
	}
	if (state.admin !== undefined && state.extraTripIds.length > 0) {
		const result = await state.admin
			.from("trips")
			.delete()
			.in("id", [...state.extraTripIds]);
		errorCount += result.error === null ? 0 : 1;
	}
	if (state.admin !== undefined) {
		for (const userId of state.resources.userIds.toReversed()) {
			errorCount += (await removeSyntheticUser(state.admin, userId)) ? 0 : 1;
		}
	}
	for (const client of state.signedInClients) {
		if (client !== undefined) {
			const result = await client.auth.signOut();
			errorCount += result.error === null ? 0 : 1;
		}
	}
	errorCount += countLocalRunResources(state.resources);
	if (state.runMarker !== undefined && errorCount === 0) {
		errorCount += (await removeRunMarker(state.runMarker)) ? 0 : 1;
	}
	return errorCount;
}
