import { fileURLToPath } from "node:url";
import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	createReceiptObjectMigrationGateway,
	migrateReceiptObject,
	parseLegacyReceiptObject,
	parseMigrationOptions,
	type ReceiptObjectMigrationGateway,
} from "../../scripts/migrate_private_receipt_objects";
import {
	requireSeed,
	seedPrivateExpense,
} from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";
import { readLocalSupabaseStatus } from "./local_supabase_status";

const sourcePayload = new Uint8Array([2, 7, 1, 8]);
const projectRoot = fileURLToPath(new URL("../../../", import.meta.url));

function legacyPath(tripId: string, receiptId: string): string {
	return `trips/${tripId}/receipts/${receiptId}.jpg`;
}

function runMigrationCli(argumentsList: readonly string[]) {
	const status = readLocalSupabaseStatus();
	return Bun.spawnSync(
		[
			"bun",
			"supabase/scripts/migrate_private_receipt_objects.ts",
			...argumentsList,
		],
		{
			cwd: projectRoot,
			stdout: "pipe",
			stderr: "pipe",
			env: {
				...process.env,
				SUPABASE_URL: status.apiUrl.href,
				SUPABASE_SERVICE_ROLE_KEY: status.serviceRoleKey,
			},
		},
	);
}

describe("Todo 8 private receipt object migration", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("rejects noncanonical, cross-receipt, and external source references", () => {
		// Given
		const tripId = crypto.randomUUID();
		const receiptId = crypto.randomUUID();

		// When
		const parsed = [
			parseLegacyReceiptObject({
				id: receiptId,
				trip_id: tripId,
				image_url: legacyPath(tripId, receiptId),
			}),
			parseLegacyReceiptObject({
				id: receiptId,
				trip_id: tripId,
				image_url: `trips/${tripId}/receipts/${crypto.randomUUID()}.jpg`,
			}),
			parseLegacyReceiptObject({
				id: receiptId,
				trip_id: tripId,
				image_url: "https://example.invalid/receipt.jpg",
			}),
		];

		// Then
		expect(parsed[0]).toEqual({
			sourcePath: legacyPath(tripId, receiptId),
			destinationPath: `trips/${tripId}/receipts/${receiptId}/${receiptId}.jpg`,
		});
		expect(parsed[1]).toBeNull();
		expect(parsed[2]).toBeNull();
	});

	it("rejects non-loopback execution and defaults to dry run", () => {
		// Given
		const receiptId = crypto.randomUUID();
		const localEnvironment = {
			SUPABASE_URL: "http://127.0.0.1:54321",
			SUPABASE_SERVICE_ROLE_KEY: "redacted-test-key",
		};

		// When
		const dryRun = parseMigrationOptions([], localEnvironment);
		const targeted = parseMigrationOptions(
			[`--receipt-id=${receiptId}`],
			localEnvironment,
		);
		const remote = () =>
			parseMigrationOptions([], {
				...localEnvironment,
				SUPABASE_URL: "https://project.supabase.co",
			});

		// Then
		expect(dryRun).toEqual({ dryRun: true, limit: 100 });
		expect(targeted).toEqual({ dryRun: true, limit: 100, receiptId });
		expect(remote).toThrow("loopback_required");
	});

	it("copies verified bytes, updates the row, deletes the legacy source, and then becomes a no-op", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));
		const receiptId = crypto.randomUUID();
		const sourcePath = legacyPath(ready.tripId, receiptId);
		const receiptWrite = await ready.a.from("receipts").insert({
			id: receiptId,
			trip_id: ready.tripId,
			expense_id: expenseId,
			image_url: sourcePath,
			created_by: ready.aId,
		});
		expect(receiptWrite.error).toBeNull();
		const sourceWrite = await ready.admin.storage
			.from("trip-assets")
			.upload(sourcePath, sourcePayload, { contentType: "image/jpeg" });
		expect(sourceWrite.error).toBeNull();
		await fixture.trackObject(sourcePath);
		const destinationPath = `trips/${ready.tripId}/receipts/${receiptId}/${receiptId}.jpg`;
		await fixture.trackObject(destinationPath);
		const gateway = createReceiptObjectMigrationGateway(ready.admin);

		// When
		const first = await migrateReceiptObject({
			row: { id: receiptId, trip_id: ready.tripId, image_url: sourcePath },
			gateway,
			dryRun: false,
		});
		const [receipt, destination, source] = await Promise.all([
			ready.admin
				.from("receipts")
				.select("image_url")
				.eq("id", receiptId)
				.single(),
			ready.admin.storage.from("trip-assets").download(destinationPath),
			ready.admin.storage.from("trip-assets").download(sourcePath),
		]);
		const second = await migrateReceiptObject({
			row: {
				id: receiptId,
				trip_id: ready.tripId,
				image_url: receipt.data?.image_url ?? "",
			},
			gateway,
			dryRun: false,
		});

		// Then
		expect(first).toEqual({ kind: "migrated" });
		expect(receipt.data?.image_url).toBe(destinationPath);
		expect(
			new Uint8Array(
				(await destination.data?.arrayBuffer()) ?? new ArrayBuffer(0),
			),
		).toEqual(sourcePayload);
		expect(source.error).not.toBeNull();
		expect(second).toEqual({ kind: "already_canonical" });
	});

	it("keeps a failed-copy receipt row and source reference unchanged", async () => {
		// Given
		const ready = fixture.ready();
		const receiptId = crypto.randomUUID();
		const sourcePath = legacyPath(ready.tripId, receiptId);
		const receiptWrite = await ready.a.from("receipts").insert({
			id: receiptId,
			trip_id: ready.tripId,
			expense_id: ready.webIndividualExpenseId,
			image_url: sourcePath,
			created_by: ready.aId,
		});
		expect(receiptWrite.error).toBeNull();
		const gateway = createReceiptObjectMigrationGateway(ready.admin);

		// When
		const result = await migrateReceiptObject({
			row: { id: receiptId, trip_id: ready.tripId, image_url: sourcePath },
			gateway,
			dryRun: false,
		});
		const [receipt, expense] = await Promise.all([
			ready.admin
				.from("receipts")
				.select("image_url")
				.eq("id", receiptId)
				.single(),
			ready.admin
				.from("expenses")
				.select("visibility")
				.eq("id", ready.webIndividualExpenseId)
				.single(),
		]);

		// Then
		expect(result).toEqual({ kind: "failed", reason: "source_unavailable" });
		expect(receipt.data?.image_url).toBe(sourcePath);
		expect(expense.data?.visibility).toBe("trip");
	});

	it("removes a fresh destination when a conditional row update is stale", async () => {
		// Given
		const tripId = crypto.randomUUID();
		const receiptId = crypto.randomUUID();
		const sourcePath = legacyPath(tripId, receiptId);
		const destinationPath = `trips/${tripId}/receipts/${receiptId}/${receiptId}.jpg`;
		let sourcePresent = true;
		let destinationPresent = false;
		const gateway: ReceiptObjectMigrationGateway = {
			async download(path) {
				if (path === sourcePath && sourcePresent)
					return new Blob([sourcePayload]);
				if (path === destinationPath && destinationPresent)
					return new Blob([sourcePayload]);
				return null;
			},
			async upload(path) {
				destinationPresent = path === destinationPath;
				return destinationPresent;
			},
			async updatePath() {
				return false;
			},
			async remove(path) {
				if (path === sourcePath) sourcePresent = false;
				if (path === destinationPath) destinationPresent = false;
				return true;
			},
		};

		// When
		const result = await migrateReceiptObject({
			row: { id: receiptId, trip_id: tripId, image_url: sourcePath },
			gateway,
			dryRun: false,
		});

		// Then
		expect(result).toEqual({ kind: "failed", reason: "stale_row" });
		expect(sourcePresent).toBeTrue();
		expect(destinationPresent).toBeFalse();
	});

	it("runs dry-run, apply, and replay through the bounded loopback CLI without path output", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));
		const receiptId = crypto.randomUUID();
		const sourcePath = legacyPath(ready.tripId, receiptId);
		const destinationPath = `trips/${ready.tripId}/receipts/${receiptId}/${receiptId}.jpg`;
		const receiptWrite = await ready.a.from("receipts").insert({
			id: receiptId,
			trip_id: ready.tripId,
			expense_id: expenseId,
			image_url: sourcePath,
			created_by: ready.aId,
		});
		expect(receiptWrite.error).toBeNull();
		const sourceWrite = await ready.admin.storage
			.from("trip-assets")
			.upload(sourcePath, sourcePayload);
		expect(sourceWrite.error).toBeNull();
		await fixture.trackObject(sourcePath);
		await fixture.trackObject(destinationPath);

		// When
		const dryRun = runMigrationCli([`--receipt-id=${receiptId}`]);
		const dryOutput = new TextDecoder().decode(dryRun.stdout);
		const unchanged = await ready.admin
			.from("receipts")
			.select("image_url")
			.eq("id", receiptId)
			.single();
		const apply = runMigrationCli(["--apply", `--receipt-id=${receiptId}`]);
		const replay = runMigrationCli(["--apply", `--receipt-id=${receiptId}`]);
		const finalRow = await ready.admin
			.from("receipts")
			.select("image_url")
			.eq("id", receiptId)
			.single();

		// Then
		expect(dryRun.exitCode).toBe(0);
		expect(dryOutput).toContain('"dryRun":true');
		expect(dryOutput).not.toContain(receiptId);
		expect(dryOutput).not.toContain(sourcePath);
		expect(unchanged.data?.image_url).toBe(sourcePath);
		expect(apply.exitCode).toBe(0);
		expect(replay.exitCode).toBe(0);
		expect(finalRow.data?.image_url).toBe(destinationPath);
		expect(new TextDecoder().decode(replay.stdout)).toContain(
			'"already_canonical":1',
		);
	});
});
