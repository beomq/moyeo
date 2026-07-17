import { type SupabaseClient } from "../../apps/web/node_modules/@supabase/supabase-js/dist/index.mjs";
import { z } from "../../apps/web/node_modules/zod/index.js";

export const receiptIdSchema = z.string().uuid();
const fileNameSchema = z.string().regex(/^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$/u);
export const receiptRowSchema = z.object({
	id: receiptIdSchema,
	trip_id: receiptIdSchema,
	image_url: z.string().min(1),
});

export type ReceiptMigrationRow = z.infer<typeof receiptRowSchema>;
export type ReceiptObjectMove = {
	readonly sourcePath: string;
	readonly destinationPath: string;
};
export type ReceiptMigrationOutcome =
	| { readonly kind: "already_canonical" }
	| { readonly kind: "would_migrate" }
	| { readonly kind: "migrated" }
	| {
			readonly kind: "failed";
			readonly reason:
				| "invalid_reference"
				| "source_unavailable"
				| "destination_mismatch"
				| "stale_row"
				| "source_delete_failed"
				| "repair_required"
				| "storage_failure";
	  };

export interface ReceiptObjectMigrationGateway {
	download(path: string): Promise<Blob | null>;
	upload(path: string, contents: Blob): Promise<boolean>;
	updatePath(input: {
		readonly receiptId: string;
		readonly tripId: string;
		readonly previousPath: string;
		readonly nextPath: string;
	}): Promise<boolean>;
	remove(path: string): Promise<boolean>;
}

class ReceiptMigrationGatewayError extends Error {
	override readonly name = "ReceiptMigrationGatewayError";

	constructor() {
		super("receipt_storage_operation_failed");
	}
}

function splitPath(path: string): readonly string[] {
	return path.split("/");
}

function canonicalPath(row: ReceiptMigrationRow, fileName: string): string {
	return `trips/${row.trip_id}/receipts/${row.id}/${fileName}`;
}

export function parseLegacyReceiptObject(
	value: unknown,
): ReceiptObjectMove | null {
	const parsed = receiptRowSchema.safeParse(value);
	if (!parsed.success) return null;
	const segments = splitPath(parsed.data.image_url);
	if (
		segments.length !== 4 ||
		segments[0] !== "trips" ||
		segments[1] !== parsed.data.trip_id ||
		segments[2] !== "receipts"
	) {
		return null;
	}
	const fileName = segments[3];
	if (
		fileName === undefined ||
		!fileName.startsWith(`${parsed.data.id}.`) ||
		!fileNameSchema.safeParse(fileName).success
	) {
		return null;
	}
	return {
		sourcePath: parsed.data.image_url,
		destinationPath: canonicalPath(parsed.data, fileName),
	};
}

function isCanonicalReceiptObject(value: unknown): boolean {
	const parsed = receiptRowSchema.safeParse(value);
	if (!parsed.success) return false;
	const segments = splitPath(parsed.data.image_url);
	return (
		segments.length === 5 &&
		segments[0] === "trips" &&
		segments[1] === parsed.data.trip_id &&
		segments[2] === "receipts" &&
		segments[3] === parsed.data.id &&
		fileNameSchema.safeParse(segments[4]).success
	);
}

export function createReceiptObjectMigrationGateway(
	client: SupabaseClient,
): ReceiptObjectMigrationGateway {
	return {
		async download(path) {
			const { data, error } = await client.storage
				.from("trip-assets")
				.download(path);
			if (error !== null) return null;
			return data;
		},
		async upload(path, contents) {
			const { data, error } = await client.storage
				.from("trip-assets")
				.upload(path, contents, { upsert: false });
			if (error !== null) throw new ReceiptMigrationGatewayError();
			return data?.path === path;
		},
		async updatePath(input) {
			const { data, error } = await client
				.from("receipts")
				.update({ image_url: input.nextPath })
				.eq("id", input.receiptId)
				.eq("trip_id", input.tripId)
				.eq("image_url", input.previousPath)
				.select("id");
			if (error !== null) throw new ReceiptMigrationGatewayError();
			return data?.length === 1;
		},
		async remove(path) {
			const { error } = await client.storage.from("trip-assets").remove([path]);
			if (error !== null) throw new ReceiptMigrationGatewayError();
			return true;
		},
	};
}

async function sameBytes(first: Blob, second: Blob): Promise<boolean> {
	const [firstHash, secondHash] = await Promise.all([
		crypto.subtle.digest("SHA-256", await first.arrayBuffer()),
		crypto.subtle.digest("SHA-256", await second.arrayBuffer()),
	]);
	return new Uint8Array(firstHash).every(
		(byte, index) => byte === new Uint8Array(secondHash)[index],
	);
}

async function rollbackPath(input: {
	readonly row: ReceiptMigrationRow;
	readonly move: ReceiptObjectMove;
	readonly gateway: ReceiptObjectMigrationGateway;
}): Promise<ReceiptMigrationOutcome> {
	try {
		const restored = await input.gateway.updatePath({
			receiptId: input.row.id,
			tripId: input.row.trip_id,
			previousPath: input.move.destinationPath,
			nextPath: input.move.sourcePath,
		});
		return restored
			? { kind: "failed", reason: "source_delete_failed" }
			: { kind: "failed", reason: "repair_required" };
	} catch (error) {
		if (error instanceof ReceiptMigrationGatewayError)
			return { kind: "failed", reason: "repair_required" };
		throw error;
	}
}

export async function migrateReceiptObject(input: {
	readonly row: ReceiptMigrationRow;
	readonly gateway: ReceiptObjectMigrationGateway;
	readonly dryRun: boolean;
}): Promise<ReceiptMigrationOutcome> {
	const move = parseLegacyReceiptObject(input.row);
	if (move === null)
		return isCanonicalReceiptObject(input.row)
			? { kind: "already_canonical" }
			: { kind: "failed", reason: "invalid_reference" };
	if (input.dryRun) return { kind: "would_migrate" };
	try {
		const source = await input.gateway.download(move.sourcePath);
		if (source === null)
			return { kind: "failed", reason: "source_unavailable" };
		let createdDestination = false;
		const existingDestination = await input.gateway.download(
			move.destinationPath,
		);
		if (
			existingDestination !== null &&
			!(await sameBytes(source, existingDestination))
		)
			return { kind: "failed", reason: "destination_mismatch" };
		if (
			existingDestination === null &&
			!(await input.gateway.upload(move.destinationPath, source))
		)
			return { kind: "failed", reason: "storage_failure" };
		if (existingDestination === null) createdDestination = true;
		const verifiedDestination = await input.gateway.download(
			move.destinationPath,
		);
		if (
			verifiedDestination === null ||
			!(await sameBytes(source, verifiedDestination))
		)
			return { kind: "failed", reason: "destination_mismatch" };
		const updated = await input.gateway.updatePath({
			receiptId: input.row.id,
			tripId: input.row.trip_id,
			previousPath: move.sourcePath,
			nextPath: move.destinationPath,
		});
		if (!updated) {
			if (!createdDestination) return { kind: "failed", reason: "stale_row" };
			try {
				return (await input.gateway.remove(move.destinationPath))
					? { kind: "failed", reason: "stale_row" }
					: { kind: "failed", reason: "repair_required" };
			} catch (error) {
				if (error instanceof ReceiptMigrationGatewayError)
					return { kind: "failed", reason: "repair_required" };
				throw error;
			}
		}
		try {
			const deleted = await input.gateway.remove(move.sourcePath);
			return deleted
				? { kind: "migrated" }
				: rollbackPath({ row: input.row, move, gateway: input.gateway });
		} catch (error) {
			if (error instanceof ReceiptMigrationGatewayError)
				return rollbackPath({ row: input.row, move, gateway: input.gateway });
			throw error;
		}
	} catch (error) {
		if (error instanceof ReceiptMigrationGatewayError)
			return { kind: "failed", reason: "storage_failure" };
		throw error;
	}
}
