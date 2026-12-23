import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { resolve } from "node:path";
import {
	requireSeed,
	seedPrivateExpense,
} from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";
import { runLocalSql } from "./local_database_support";
import { readLocalSupabaseStatus } from "./local_supabase_status";

const edgePort = 18085;
const edgeUrl = `http://127.0.0.1:${edgePort}`;

async function accessToken(
	client: ReturnType<PrivacyFixture["ready"]>["a"],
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
	throw new TypeError("local_lifecycle_round2_edge_unavailable");
}

function deleteTripRequest(tripId: string, key: string, token: string): Request {
	return new Request(edgeUrl, {
		method: "POST",
		headers: {
			"content-type": "application/json",
			authorization: `Bearer ${token}`,
		},
		body: JSON.stringify({
			action: "delete_trip",
			tripId,
			idempotencyKey: key,
		}),
	});
}

function eraseAccountRequest(token?: string): Request {
	return new Request(edgeUrl, {
		method: "POST",
		headers: {
			"content-type": "application/json",
			...(token === undefined ? {} : { authorization: `Bearer ${token}` }),
		},
		body: JSON.stringify({ action: "erase_account" }),
	});
}

function requireLocalSql(sql: string, failure: string): string {
	const result = runLocalSql(sql);
	if (!result.succeeded) throw new TypeError(failure);
	return result.output;
}

function revokedTripEnvelope(
	tripId: string,
	expenseId: string,
	receiptId: string,
	receiptPath: string,
): string {
	return requireLocalSql(
		`select concat_ws('|',
      (select count(*) from public.trips where id = '${tripId}'),
      (select count(*) from public.expenses where id = '${expenseId}'),
      (select count(*) from public.receipts where id = '${receiptId}'),
      (select count(*) from storage.objects
        where bucket_id = 'trip-assets' and name = '${receiptPath}')
    );`,
		"revoked_trip_envelope_count_unavailable",
	);
}

function counterpartyErasureCensus(
	subjectId: string,
	legacyExpenseId: string,
	validExpenseId: string,
	legacyReceiptId: string,
	legacyObjectPath: string,
): string {
	return requireLocalSql(
		`select concat_ws('|',
      (select count(*) from public.expenses where id = '${legacyExpenseId}'),
      (select count(*) from public.expenses where id = '${validExpenseId}'),
      (select count(*) from public.expense_participants
        where expense_id = '${validExpenseId}' and user_id = '${subjectId}'),
      (select count(*) from public.receipts where id = '${legacyReceiptId}'),
      (select count(*) from storage.objects
        where bucket_id = 'trip-assets' and name = '${legacyObjectPath}'),
      (select count(*) from auth.users where id = '${subjectId}'),
      (select count(*) from private.account_erasure_jobs
        where subject_id = '${subjectId}' and status = 'completed')
    );`,
		"counterparty_erasure_census_unavailable",
	);
}

function authFailureCensus(subjectId: string): string {
	return requireLocalSql(
		`select concat_ws('|',
      (select count(*) from auth.users where id = '${subjectId}'),
      (select count(*) from public.profiles where id = '${subjectId}'),
      (select count(*) from private.account_erasure_jobs
        where subject_id = '${subjectId}'),
      (select count(*) from private.account_erasure_jobs
        where subject_id = '${subjectId}' and status = 'failed')
    );`,
		"auth_failure_census_unavailable",
	);
}

function tripLifecycleCensus(tripId: string): string {
	return requireLocalSql(
		`select concat_ws('|',
      (select count(*) from public.trips where id = '${tripId}'),
      (select count(*) from public.expenses where trip_id = '${tripId}'),
      (select count(*) from storage.objects
        where bucket_id = 'trip-assets' and name like 'trips/${tripId}/%'),
      coalesce((
        select status
        from private.trip_deletion_jobs
        where trip_id = '${tripId}'
        order by created_at desc, id desc
        limit 1
      ), 'none')
    );`,
		"trip_lifecycle_census_unavailable",
	);
}

type TripDeletionFaultTarget = "storage" | "database";

type InstalledTripDeletionFault = {
	readonly functionName: string;
	readonly triggerName: string;
	readonly relation: "storage.objects" | "public.trips";
};

function installTripDeletionFault(
	target: TripDeletionFaultTarget,
): InstalledTripDeletionFault {
	const suffix = crypto.randomUUID().replaceAll("-", "");
	const relation = target === "storage" ? "storage.objects" : "public.trips";
	const functionName = `todo9_round2_${target}_delete_fault_${suffix}`;
	const triggerName = `todo9_round2_${target}_delete_trigger_${suffix}`;
	requireLocalSql(
		`create function private.${functionName}()
       returns trigger
       language plpgsql
       as $$ begin raise exception 'todo9_round2_${target}_delete_fault'; end; $$;
       create trigger ${triggerName}
       before delete on ${relation}
       for each row execute function private.${functionName}();`,
		"trip_deletion_fault_install_failed",
	);
	return { functionName, triggerName, relation };
}

function removeTripDeletionFault(fault: InstalledTripDeletionFault): void {
	requireLocalSql(
		`drop trigger if exists ${fault.triggerName} on ${fault.relation};
     drop function if exists private.${fault.functionName}();`,
		"trip_deletion_fault_remove_failed",
	);
}

async function seedTripDeletionEnvelope(fixture: PrivacyFixture): Promise<{
	readonly key: string;
	readonly token: string;
	readonly tripId: string;
}> {
	const ready = fixture.ready();
	const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));
	const receiptId = crypto.randomUUID();
	const receiptPath = `trips/${ready.tripId}/receipts/${receiptId}/receipt.jpg`;
	const receipt = await ready.a.from("receipts").insert({
		id: receiptId,
		trip_id: ready.tripId,
		expense_id: expenseId,
		image_url: receiptPath,
		created_by: ready.aId,
	});
	expect(receipt.error).toBeNull();
	const object = await ready.a.storage
		.from("trip-assets")
		.upload(receiptPath, new Uint8Array([1]));
	expect(object.error).toBeNull();
	await fixture.trackObject(receiptPath);
	return {
		key: crypto.randomUUID(),
		token: await accessToken(ready.b),
		tripId: ready.tripId,
	};
}

describe("Todo 9 round 2 local Edge lifecycle regressions", () => {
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
	}, 60_000);

	afterAll(async () => {
		if (edge !== null) {
			edge.kill();
			await edge.exited;
		}
	}, 60_000);

	it("denies a revoked former owner from resuming their live exact-key deletion job", async () => {
		const fixture = new PrivacyFixture();
		await fixture.initialize();
		try {
			// Given
			const ready = fixture.ready();
			const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));
			const receiptId = crypto.randomUUID();
			const receiptPath = `trips/${ready.tripId}/receipts/${receiptId}/receipt.jpg`;
			const receipt = await ready.a.from("receipts").insert({
				id: receiptId,
				trip_id: ready.tripId,
				expense_id: expenseId,
				image_url: receiptPath,
				created_by: ready.aId,
			});
			expect(receipt.error).toBeNull();
			const object = await ready.a.storage
				.from("trip-assets")
				.upload(receiptPath, new Uint8Array([1]));
			expect(object.error).toBeNull();
			await fixture.trackObject(receiptPath);
			const token = await accessToken(ready.b);
			const key = crypto.randomUUID();
			const pending = await ready.b.rpc("request_trip_deletion", {
				p_trip_id: ready.tripId,
				p_idempotency_key: key,
			});
			expect(pending.error).toBeNull();
			const transfer = await ready.b.rpc("transfer_trip_ownership", {
				p_trip_id: ready.tripId,
				p_new_owner_id: ready.aId,
			});
			expect(transfer.error).toBeNull();
			expect(transfer.data).toBe(ready.aId);
			const revocation = await ready.admin
				.from("trip_members")
				.delete()
				.eq("trip_id", ready.tripId)
				.eq("user_id", ready.bId)
				.select("user_id");
			expect(revocation.error).toBeNull();
			expect(revocation.data).toEqual([{ user_id: ready.bId }]);
			const formerAccess = await ready.b.from("trips").select("id").eq("id", ready.tripId);
			expect(formerAccess.error).toBeNull();
			expect(formerAccess.data).toEqual([]);
			const owners = await ready.a.from("trip_members").select("user_id")
				.eq("trip_id", ready.tripId).eq("role", "owner").eq("status", "accepted");
			expect(owners.error).toBeNull();
			expect(owners.data).toEqual([{ user_id: ready.aId }]);

			// When
			const response = await fetch(deleteTripRequest(ready.tripId, key, token));

			// Then
			expect(response.status).toBe(404);
			expect(await response.text()).toBe('{"error":"not_found"}');
			expect(
				revokedTripEnvelope(ready.tripId, expenseId, receiptId, receiptPath),
			).toBe("1|1|1|1");
		} finally {
			expect(await fixture.cleanup()).toBe(0);
		}
	}, 60_000);

	it("preserves a counterparty legacy private envelope and resumes a lost successful erasure response", async () => {
		const fixture = new PrivacyFixture();
		await fixture.initialize();
		try {
			// Given
			const ready = fixture.ready();
			const validExpenseId = requireSeed(await seedPrivateExpense(ready, "b"));
			const validParticipant = requireLocalSql(
				`begin;
         set local session_replication_role = replica;
         insert into public.expense_participants (id, expense_id, user_id, amount)
         values ('${crypto.randomUUID()}', '${validExpenseId}', '${ready.aId}', 1);
         commit;`,
				"valid_private_participant_fixture_unavailable",
			);
			expect(validParticipant).toBe("");
			const legacyExpenseId = crypto.randomUUID();
			const legacyExpense = requireLocalSql(
				`begin;
         set local session_replication_role = replica;
         insert into public.expenses (
           id, trip_id, title, total_amount, currency, fx_rate, paid_by,
           split_type, expense_date, created_by, usage_type, visibility, memo
         ) values (
           '${legacyExpenseId}', '${ready.tripId}', 'legacy', 1, 'KRW', 1,
           '${ready.aId}', 'equal', date '2026-01-01', '${ready.bId}', 'individual',
           'private', '{}'
         );
         commit;`,
				"legacy_counterparty_private_fixture_unavailable",
			);
			expect(legacyExpense).toBe("");
			const legacyReceiptId = crypto.randomUUID();
			const legacyObjectPath = `trips/${ready.tripId}/receipts/${legacyReceiptId}/receipt.jpg`;
			const receipt = await ready.b.from("receipts").insert({
				id: legacyReceiptId,
				trip_id: ready.tripId,
				expense_id: null,
				image_url: legacyObjectPath,
				created_by: ready.bId,
			});
			expect(receipt.error).toBeNull();
			const object = await ready.b.storage
				.from("trip-assets")
				.upload(legacyObjectPath, new Uint8Array([1]));
			expect(object.error).toBeNull();
			await fixture.trackObject(legacyObjectPath);
			const token = await accessToken(ready.a);

			// When
			const first = await fetch(eraseAccountRequest(token));
			const resumed = await fetch(eraseAccountRequest(token));
			const wrongCapability = await fetch(
				eraseAccountRequest("not-a-real-account-erasure-capability"),
			);
			const anonymous = await fetch(eraseAccountRequest());

			// Then
			expect(first.status).toBe(200);
			expect(await first.json()).toEqual({ status: "completed" });
			expect(resumed.status).toBe(200);
			expect(await resumed.json()).toEqual({ status: "completed" });
			expect(wrongCapability.status).toBe(404);
			expect(await wrongCapability.text()).toBe('{"error":"not_found"}');
			expect(anonymous.status).toBe(404);
			expect(await anonymous.text()).toBe('{"error":"not_found"}');
			expect(
			counterpartyErasureCensus(
				ready.aId,
				legacyExpenseId,
				validExpenseId,
				legacyReceiptId,
				legacyObjectPath,
			),
		).toBe("1|1|0|1|1|0|1");
		} finally {
			expect(await fixture.cleanup()).toBe(0);
		}
	}, 60_000);

	it("keeps a failed account-erasure job until auth deletion can be retried", async () => {
		const fixture = new PrivacyFixture();
		const faultSuffix = crypto.randomUUID().replaceAll("-", "");
		const faultFunction = `todo9_round2_auth_delete_fault_${faultSuffix}`;
		let faultInstalled = false;
		await fixture.initialize();
		try {
			// Given
			const ready = fixture.ready();
			const token = await accessToken(ready.a);
			requireLocalSql(
				`create function private.${faultFunction}()
         returns trigger
         language plpgsql
         as $$ begin raise exception 'todo9_auth_delete_fault'; end; $$;
         create trigger ${faultFunction}
         before delete on auth.users
         for each row execute function private.${faultFunction}();`,
				"auth_delete_fault_install_failed",
			);
			faultInstalled = true;

			// When
			const failed = await fetch(eraseAccountRequest(token));

			// Then
			expect(failed.status).toBe(500);
			expect(await failed.text()).toBe('{"error":"operation_failed"}');
			expect(authFailureCensus(ready.aId)).toBe("1|0|1|1");

			requireLocalSql(
				`drop trigger ${faultFunction} on auth.users;
         drop function private.${faultFunction}();`,
				"auth_delete_fault_remove_failed",
			);
			faultInstalled = false;
			const retried = await fetch(eraseAccountRequest(token));
			expect(retried.status).toBe(200);
			expect(await retried.json()).toEqual({ status: "completed" });
		} finally {
			if (faultInstalled) {
				requireLocalSql(
					`drop trigger if exists ${faultFunction} on auth.users;
           drop function if exists private.${faultFunction}();`,
					"auth_delete_fault_cleanup_failed",
				);
			}
			expect(await fixture.cleanup()).toBe(0);
		}
	}, 60_000);

	it("keeps storage and database fault retries plus post-delete terminal retry", async () => {
		for (const target of ["storage", "database"] as const) {
			const fixture = new PrivacyFixture();
			let fault: InstalledTripDeletionFault | null = null;
			await fixture.initialize();
			try {
				const command = await seedTripDeletionEnvelope(fixture);
				fault = installTripDeletionFault(target);
				const failed = await fetch(
					deleteTripRequest(command.tripId, command.key, command.token),
				);
				expect(failed.status).toBe(500);
				expect(await failed.text()).toBe('{"error":"operation_failed"}');
				expect(tripLifecycleCensus(command.tripId)).toBe(
					target === "storage"
						? "1|2|1|failed"
						: "1|2|0|failed",
				);
				removeTripDeletionFault(fault);
				fault = null;
				const retried = await fetch(
					deleteTripRequest(command.tripId, command.key, command.token),
				);
				const terminal = await fetch(
					deleteTripRequest(command.tripId, command.key, command.token),
				);
				const retriedBody = await retried.text();
				expect(retried.status).toBe(200);
				expect(retriedBody).toBe('{"status":"completed"}');
				expect(terminal.status).toBe(200);
				expect(await terminal.json()).toEqual({ status: "completed" });
				expect(tripLifecycleCensus(command.tripId)).toBe("0|0|0|completed");
			} finally {
				if (fault !== null) removeTripDeletionFault(fault);
				expect(await fixture.cleanup()).toBe(0);
			}
		}
	}, 120_000);

	it("serializes ten rounds of eight same-key trip deletion requests", async () => {
		for (let round = 0; round < 10; round += 1) {
			const fixture = new PrivacyFixture();
			await fixture.initialize();
			try {
				const ready = fixture.ready();
				const token = await accessToken(ready.b);
				const key = crypto.randomUUID();
				const responses = await Promise.all(
					Array.from({ length: 8 }, () =>
						fetch(deleteTripRequest(ready.tripId, key, token))
					),
				);
				const outcomes = await Promise.all(
					responses.map(async (response) => `${response.status}:${await response.text()}`),
				);
				const resumed = await fetch(
					deleteTripRequest(ready.tripId, key, token),
				);
				expect(outcomes).toEqual(
					Array.from({ length: 8 }, () => '200:{"status":"completed"}'),
				);
				expect(resumed.status).toBe(200);
				expect(await resumed.json()).toEqual({ status: "completed" });
				expect(tripLifecycleCensus(ready.tripId)).toBe("0|0|0|completed");
			} finally {
				expect(await fixture.cleanup()).toBe(0);
			}
		}
	}, 120_000);
});
