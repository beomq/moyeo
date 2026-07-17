import {
	mkdir,
	readdir,
	readFile,
	rename,
	unlink,
	writeFile,
} from "node:fs/promises";
import { join } from "node:path";
import type { SupabaseClient } from "../../../apps/web/node_modules/@supabase/supabase-js/dist/index.mjs";
import { z } from "../../../apps/web/node_modules/zod/index.js";
import {
	countLocalRunResources,
	removePrivateRunRows,
} from "./privacy_resource_cleanup";

const uuidSchema = z.string().uuid();
const markerNameSchema = z
	.string()
	.regex(
		/^\d+-[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i,
	);
const markerLedgerSchema = z.object({
	schemaVersion: z.literal(1),
	userIds: z.array(uuidSchema),
	tripIds: z.array(uuidSchema),
	objectPaths: z.array(z.string().min(1)),
});
export type MarkerLedger = z.infer<typeof markerLedgerSchema>;
const markerDirectory = join(
	Bun.env["TMPDIR"] ?? "/tmp",
	"trip-expense-privacy-contract-markers",
);

export type RunMarker = {
	readonly name: string;
	readonly label: string;
	readonly filePath: string;
};

export type RunResource =
	| { readonly kind: "user"; readonly id: string }
	| { readonly kind: "trip"; readonly id: string }
	| { readonly kind: "object"; readonly path: string };

export async function removeSyntheticUser(
	admin: SupabaseClient,
	userId: string,
): Promise<boolean> {
	const result = await admin.auth.admin.deleteUser(userId);
	return result.error === null || result.error.code === "user_not_found";
}

function markerFromName(name: string): RunMarker {
	const parsed = markerNameSchema.parse(name);
	return {
		name: parsed,
		label: `privacy-contract-${parsed}`,
		filePath: join(markerDirectory, parsed),
	};
}

function processIsAlive(pid: number): boolean {
	try {
		process.kill(pid, 0);
		return true;
	} catch (error) {
		if (error instanceof Error) {
			return false;
		}
		throw error;
	}
}

async function readLedger(marker: RunMarker): Promise<MarkerLedger | null> {
	try {
		return markerLedgerSchema.parse(
			JSON.parse(await readFile(marker.filePath, "utf8")),
		);
	} catch (error) {
		if (error instanceof Error) {
			return null;
		}
		throw error;
	}
}

export async function readRunMarkerLedger(
	marker: RunMarker,
): Promise<MarkerLedger> {
	const ledger = await readLedger(marker);
	if (ledger === null) {
		throw new TypeError("Run marker ledger is unavailable");
	}
	return ledger;
}

export async function createRunMarker(pid = process.pid): Promise<RunMarker> {
	await mkdir(markerDirectory, { recursive: true });
	const marker = markerFromName(`${pid}-${crypto.randomUUID()}`);
	const emptyLedger = {
		schemaVersion: 1,
		userIds: [],
		tripIds: [],
		objectPaths: [],
	} as const;
	await writeFile(marker.filePath, JSON.stringify(emptyLedger), { flag: "wx" });
	return marker;
}

export async function registerRunResource(
	marker: RunMarker,
	resource: RunResource,
): Promise<void> {
	const ledger = await readRunMarkerLedger(marker);
	const userIds = [...ledger.userIds];
	const tripIds = [...ledger.tripIds];
	const objectPaths = [...ledger.objectPaths];
	switch (resource.kind) {
		case "user":
			userIds.push(uuidSchema.parse(resource.id));
			break;
		case "trip":
			tripIds.push(uuidSchema.parse(resource.id));
			break;
		case "object":
			objectPaths.push(resource.path);
			break;
		default: {
			const impossible: never = resource;
			throw new TypeError(`Unsupported run resource: ${String(impossible)}`);
		}
	}
	const nextLedger = markerLedgerSchema.parse({
		schemaVersion: 1,
		userIds: [...new Set(userIds)],
		tripIds: [...new Set(tripIds)],
		objectPaths: [...new Set(objectPaths)],
	});
	const nextPath = `${marker.filePath}.next`;
	await writeFile(nextPath, JSON.stringify(nextLedger));
	await rename(nextPath, marker.filePath);
}

export async function removeRunMarker(marker: RunMarker): Promise<boolean> {
	try {
		await unlink(marker.filePath);
		return true;
	} catch (error) {
		if (error instanceof Error) {
			return false;
		}
		throw error;
	}
}

export async function sweepInterruptedRuns(
	admin: SupabaseClient,
): Promise<number> {
	await mkdir(markerDirectory, { recursive: true });
	const names = await readdir(markerDirectory);
	let swept = 0;
	for (const candidate of names) {
		const parsed = markerNameSchema.safeParse(candidate);
		if (!parsed.success) {
			continue;
		}
		const marker = markerFromName(parsed.data);
		const pid = Number(marker.name.slice(0, marker.name.indexOf("-")));
		if (processIsAlive(pid)) {
			continue;
		}
		const ledger = await readLedger(marker);
		if (ledger === null) {
			continue;
		}
		const discoveredTrips = await admin
			.from("trips")
			.select("id")
			.eq("title", marker.label);
		const discoveredUsers = await admin.auth.admin.listUsers({
			page: 1,
			perPage: 1000,
		});
		if (discoveredTrips.error !== null || discoveredUsers.error !== null) {
			continue;
		}
		const fallbackTrips = z
			.array(z.object({ id: uuidSchema }))
			.safeParse(discoveredTrips.data);
		if (!fallbackTrips.success) {
			continue;
		}
		const tripIds = [
			...new Set([
				...ledger.tripIds,
				...fallbackTrips.data.map((trip) => trip.id),
			]),
		];
		const userIds = [
			...new Set([
				...ledger.userIds,
				...discoveredUsers.data.users
					.filter((user) => user.email?.startsWith(`${marker.label}-`) === true)
					.map((user) => user.id),
			]),
		];
		const resources = {
			userIds,
			tripIds,
			objectPaths: ledger.objectPaths,
		} as const;
		const privateRemovalSucceeded = removePrivateRunRows(resources);
		const storageRemoval =
			ledger.objectPaths.length === 0
				? { error: null }
				: await admin.storage.from("trip-assets").remove(ledger.objectPaths);
		const tripRemoval =
			tripIds.length === 0
				? { error: null }
				: await admin.from("trips").delete().in("id", tripIds);
		let userRemovalErrors = 0;
		for (const userId of userIds) {
			userRemovalErrors += (await removeSyntheticUser(admin, userId)) ? 0 : 1;
		}
		if (
			!privateRemovalSucceeded ||
			storageRemoval.error !== null ||
			tripRemoval.error !== null ||
			userRemovalErrors > 0 ||
			countLocalRunResources(resources) > 0 ||
			!(await removeRunMarker(marker))
		) {
			continue;
		}
		swept += 1;
	}
	return swept;
}

export function markerFilePath(marker: RunMarker): string {
	return marker.filePath;
}
