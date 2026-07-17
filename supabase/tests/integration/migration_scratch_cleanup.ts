import { unlinkSync } from "node:fs";
import { mkdir, readdir, readFile, unlink, writeFile } from "node:fs/promises";
import { join } from "node:path";
import { z } from "../../../apps/web/node_modules/zod/index.js";

const databaseNameSchema = z
	.string()
	.regex(/^expense_privacy_scratch_\d+_[0-9a-f]{32}$/);
const markerNameSchema = z.string().regex(/^\d+-[0-9a-f-]{36}$/);
const markerSchema = z.object({
	pid: z.number().int().positive(),
	databaseName: databaseNameSchema,
});
const markerDirectory = join(
	Bun.env["TMPDIR"] ?? "/tmp",
	"trip-expense-privacy-scratch-markers",
);
const activeCleanup = new Map<string, () => void>();

function cleanupActiveScratch(): void {
	for (const cleanup of activeCleanup.values()) {
		cleanup();
	}
}

process.once("exit", cleanupActiveScratch);
process.once("SIGINT", () => {
	cleanupActiveScratch();
	process.exit(130);
});
process.once("SIGTERM", () => {
	cleanupActiveScratch();
	process.exit(143);
});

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

export async function removeScratchMarker(filePath: string): Promise<void> {
	try {
		await unlink(filePath);
	} catch (error) {
		if (error instanceof Error && "code" in error && error.code === "ENOENT") {
			return;
		}
		throw error;
	}
}

export async function createScratchMarker(
	databaseName: string,
): Promise<string> {
	const parsedName = databaseNameSchema.parse(databaseName);
	await mkdir(markerDirectory, { recursive: true });
	const markerPath = join(
		markerDirectory,
		`${process.pid}-${crypto.randomUUID()}`,
	);
	await writeFile(
		markerPath,
		JSON.stringify({ pid: process.pid, databaseName: parsedName }),
		{ flag: "wx" },
	);
	return markerPath;
}

export function registerScratchCleanup(
	databaseName: string,
	markerPath: string,
	dropDatabase: () => void,
): void {
	const parsedName = databaseNameSchema.parse(databaseName);
	activeCleanup.set(parsedName, () => {
		try {
			dropDatabase();
		} catch {
			return;
		}
		try {
			unlinkSync(markerPath);
		} catch {
			return;
		}
	});
}

export function unregisterScratchCleanup(databaseName: string): void {
	activeCleanup.delete(databaseNameSchema.parse(databaseName));
}

export async function sweepScratchMarkers(
	dropDatabase: (databaseName: string) => void,
): Promise<number> {
	await mkdir(markerDirectory, { recursive: true });
	let swept = 0;
	for (const candidate of await readdir(markerDirectory)) {
		if (!markerNameSchema.safeParse(candidate).success) {
			continue;
		}
		const filePath = join(markerDirectory, candidate);
		let decoded: unknown;
		try {
			decoded = JSON.parse(await readFile(filePath, "utf8"));
		} catch {
			await removeScratchMarker(filePath);
			continue;
		}
		const marker = markerSchema.safeParse(decoded);
		if (!marker.success) {
			await removeScratchMarker(filePath);
			continue;
		}
		if (processIsAlive(marker.data.pid)) {
			continue;
		}
		dropDatabase(marker.data.databaseName);
		await removeScratchMarker(filePath);
		swept += 1;
	}
	return swept;
}
