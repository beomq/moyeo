import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { resolve } from "node:path";
import {
	requireSeed,
	seedPrivateExpense,
	seedTripExpense,
} from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";
import { runLocalSql } from "./local_database_support";
import { readLocalSupabaseStatus } from "./local_supabase_status";

const edgePort = 18082;
const edgeUrl = `http://127.0.0.1:${edgePort}`;

async function accessToken(
	client: ReturnType<PrivacyFixture["ready"]>["b"],
): Promise<string> {
	const { data, error } = await client.auth.getSession();
	expect(error).toBeNull();
	const token = data.session?.access_token;
	if (token === undefined) throw new TypeError("synthetic_session_missing");
	return token;
}

async function waitForEdge(): Promise<void> {
	for (let attempt = 0; attempt < 30; attempt += 1) {
		try {
			const response = await fetch(edgeUrl, { method: "POST" });
			if (response.status > 0) return;
		} catch (error) {
			if (!(error instanceof Error)) throw error;
		}
		await Bun.sleep(100);
	}
	throw new TypeError("local_delete_trip_edge_unavailable");
}

function deletionRequest(tripId: string, key: string, token?: string): Request {
	return new Request(edgeUrl, {
		method: "POST",
		headers: {
			"content-type": "application/json",
			...(token === undefined ? {} : { authorization: `Bearer ${token}` }),
		},
		body: JSON.stringify({
			action: "delete_trip",
			tripId,
			idempotencyKey: key,
		}),
	});
}

function countTripEnvelope(tripId: string): string {
	const result = runLocalSql(`
    select concat_ws('|',
      (select count(*) from public.trips where id = '${tripId}'),
      (select count(*) from public.expenses where trip_id = '${tripId}'),
      (select count(*) from public.expense_participants participant
        join public.expenses expense on expense.id = participant.expense_id
        where expense.trip_id = '${tripId}'),
      (select count(*) from public.expense_items item
        join public.expenses expense on expense.id = item.expense_id
        where expense.trip_id = '${tripId}'),
      (select count(*) from public.receipts where trip_id = '${tripId}'),
      (select count(*) from storage.objects
        where bucket_id = 'trip-assets'
          and (name like 'trips/${tripId}/%' or name like 'shopping/${tripId}/%'))
    );
  `);
	if (!result.succeeded) throw new TypeError("trip_envelope_count_unavailable");
	return result.output;
}

describe("Todo 9 local delete-trip-private Edge lifecycle", () => {
	const fixture = new PrivacyFixture();
	let edge: ReturnType<typeof Bun.spawn> | null = null;

	beforeAll(async () => {
		const status = readLocalSupabaseStatus();
		edge = Bun.spawn(
			[
				"deno",
				"run",
				"--allow-env",
				"--allow-net",
				"supabase/functions/delete-trip-private/index.ts",
			],
			{
				cwd: resolve(import.meta.dir, "../../.."),
				stdout: "pipe",
				stderr: "pipe",
				env: {
					...process.env,
					SUPABASE_URL: status.apiUrl.href,
					SUPABASE_ANON_KEY: status.anonKey,
					SUPABASE_SERVICE_ROLE_KEY: status.serviceRoleKey,
					PORT: String(edgePort),
				},
			},
		);
		await waitForEdge();
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		if (edge !== null) {
			edge.kill();
			await edge.exited;
		}
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("deletes a trip's private envelope only for the exact owner key and resumes after a lost response", async () => {
		// Given
		const ready = fixture.ready();
		const privateExpenseId = requireSeed(await seedPrivateExpense(ready, "b"));
		const publicExpenseId = requireSeed(await seedTripExpense(ready, "a"));
		const receiptId = crypto.randomUUID();
		const receiptPath = `trips/${ready.tripId}/receipts/${receiptId}/receipt.jpg`;
		const photoPath = `trips/${ready.tripId}/photos/${crypto.randomUUID()}/photo.jpg`;
		const shoppingPath = `shopping/${ready.tripId}/${crypto.randomUUID()}/item.jpg`;
		const receiptWrite = await ready.b.from("receipts").insert({
			id: receiptId,
			trip_id: ready.tripId,
			expense_id: privateExpenseId,
			image_url: receiptPath,
			created_by: ready.bId,
		});
		expect(receiptWrite.error).toBeNull();
		for (const path of [receiptPath, photoPath, shoppingPath]) {
			const objectWrite = await ready.b.storage
				.from("trip-assets")
				.upload(path, new Uint8Array([1]));
			expect(objectWrite.error).toBeNull();
			await fixture.trackObject(path);
		}
		const participantWrite = await ready.a.from("expense_participants").insert({
			id: crypto.randomUUID(),
			expense_id: publicExpenseId,
			user_id: ready.bId,
			amount: 1,
		});
		expect(participantWrite.error).toBeNull();
		const itemWrite = await ready.a.from("expense_items").insert({
			id: crypto.randomUUID(),
			expense_id: publicExpenseId,
			name: crypto.randomUUID(),
			amount: 1,
			quantity: 1,
		});
		expect(itemWrite.error).toBeNull();
		const ownerToken = await accessToken(ready.b);
		const editorToken = await accessToken(ready.a);
		const memberToken = await accessToken(ready.c);
		const nonmemberToken = await accessToken(ready.nonmember);
		const key = ready.tripId;
		const differentKey = crypto.randomUUID();

		// When
		const malformed = await fetch(
			new Request(edgeUrl, {
				method: "POST",
				headers: {
					"content-type": "application/json",
					authorization: `Bearer ${ownerToken}`,
				},
				body: JSON.stringify({ action: "delete_trip", tripId: ready.tripId }),
			}),
		);
		const deniedResponses = await Promise.all([
			fetch(deletionRequest(ready.tripId, key, editorToken)),
			fetch(deletionRequest(ready.tripId, key, memberToken)),
			fetch(deletionRequest(ready.tripId, key, nonmemberToken)),
			fetch(deletionRequest(ready.tripId, key)),
		]);
		const deniedBodies = await Promise.all(
			deniedResponses.map((response) => response.text()),
		);
		const response = await fetch(deletionRequest(ready.tripId, key, ownerToken));
		const resumed = await fetch(deletionRequest(ready.tripId, key, ownerToken));
		const postDeletionDenials = await Promise.all([
			fetch(deletionRequest(ready.tripId, differentKey, ownerToken)),
			fetch(deletionRequest(ready.tripId, key, editorToken)),
		]);
		const postDeletionBodies = await Promise.all(
			postDeletionDenials.map((denial) => denial.text()),
		);

		// Then
		expect(malformed.status).toBe(400);
		expect(deniedResponses.map((denial) => denial.status)).toEqual([
			404,
			404,
			404,
			404,
		]);
		expect(deniedBodies).toEqual([
			'{"error":"not_found"}',
			'{"error":"not_found"}',
			'{"error":"not_found"}',
			'{"error":"not_found"}',
		]);
		expect(response.status).toBe(200);
		expect(await response.json()).toEqual({ status: "completed" });
		expect(resumed.status).toBe(200);
		expect(await resumed.json()).toEqual({ status: "completed" });
		expect(postDeletionDenials.map((denial) => denial.status)).toEqual([404, 404]);
		expect(postDeletionBodies).toEqual([
		'{"error":"not_found"}',
		'{"error":"not_found"}',
		]);
		expect(countTripEnvelope(ready.tripId)).toBe("0|0|0|0|0|0");
	});
});
