import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	requireSeed,
	seedPrivateExpense,
} from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";
import { waitForStreamMatch } from "./global_trip_test_support";
import { runLocalSql } from "./local_database_support";
import { readLocalSupabaseStatus } from "./local_supabase_status";

const edgePort = 18083;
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

function accountRequest(token: string): Request {
	return new Request(edgeUrl, {
		method: "POST",
		headers: {
			"content-type": "application/json",
			authorization: `Bearer ${token}`,
		},
		body: JSON.stringify({ action: "erase_account" }),
	});
}

function countAccountResidue(subjectId: string, ownedTripId: string): string {
	const result = runLocalSql(`
    select concat_ws('|',
      (select count(*) from auth.users where id = '${subjectId}'),
      (select count(*) from public.profiles where id = '${subjectId}'),
      (select count(*) from public.trips where id = '${ownedTripId}'),
      (select count(*) from public.expenses where created_by = '${subjectId}' or paid_by = '${subjectId}'),
      (select count(*) from public.expense_participants where user_id = '${subjectId}'),
      (select count(*) from public.receipts where created_by = '${subjectId}'),
      (select count(*) from public.photos where uploaded_by = '${subjectId}'),
      (select count(*) from public.shopping_items where created_by = '${subjectId}'),
      (select count(*) from storage.objects
        where bucket_id = 'trip-assets' and owner_id = '${subjectId}'),
      (select count(*) from private.trip_deletion_jobs where requested_by = '${subjectId}'),
      (select count(*) from public.personal_visit_journeys where owner_id = '${subjectId}'),
      (select count(*) from public.personal_visit_destinations destination
        join public.personal_visit_journeys journey on journey.id = destination.journey_id
        where journey.owner_id = '${subjectId}'),
      (select count(*) from private.account_erasure_jobs where subject_id = '${subjectId}')
    );
  `);
	if (!result.succeeded) throw new TypeError("account_residue_count_unavailable");
	return result.output;
}

function countCounterpartyPrivateEnvelope(
	expenseId: string,
	subjectId: string,
	receiptPath: string,
): string {
	const result = runLocalSql(`
    select concat_ws('|',
      (select count(*) from public.expenses where id = '${expenseId}'),
      (select count(*) from public.expense_participants
        where expense_id = '${expenseId}' and user_id = '${subjectId}'),
      (select count(*) from public.receipts where expense_id = '${expenseId}'),
      (select count(*) from storage.objects
        where bucket_id = 'trip-assets' and name = '${receiptPath}')
    );
  `);
	if (!result.succeeded) {
		throw new TypeError("counterparty_private_envelope_count_unavailable");
	}
	return result.output;
}

describe("Todo 9 local account-erasure Edge lifecycle", () => {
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
				cwd: decodeURIComponent(new URL("../../..", import.meta.url).pathname),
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
		await waitForStreamMatch(
			edge.stderr,
			/^Listening on https?:\/\/\S+/m,
			30_000,
			"local_account_erasure_edge_unavailable",
		);
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		if (edge !== null) {
			edge.kill();
			await edge.exited;
		}
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("erases the verified subject after private objects and cross-owner payer references are drained", async () => {
		// Given
		const ready = fixture.ready();
		const ownedTripId = crypto.randomUUID();
		await fixture.trackExtraTrip(ownedTripId);
		const ownedTripWrite = await ready.admin.from("trips").insert({
			id: ownedTripId,
			title: crypto.randomUUID(),
			start_date: "2026-01-01",
			end_date: "2026-01-02",
			base_currency: "KRW",
			created_by: ready.aId,
		});
		expect(ownedTripWrite.error).toBeNull();
		const ownedMembership = await ready.admin.from("trip_members").insert({
			trip_id: ownedTripId,
			user_id: ready.aId,
			role: "owner",
			status: "accepted",
			joined_at: new Date().toISOString(),
		});
		expect(ownedMembership.error).toBeNull();

		const transferredTrip = await ready.a.rpc("create_trip_with_owner", {
			p_title: crypto.randomUUID(),
			p_start_date: "2026-02-01",
			p_end_date: "2026-02-02",
			p_description: "",
			p_base_currency: "KRW",
			p_gphotos_album_url: "",
		});
		expect(transferredTrip.error).toBeNull();
		const transferredTripId = transferredTrip.data as string;
		await fixture.trackExtraTrip(transferredTripId);
		const acceptedSuccessor = await ready.admin.from("trip_members").insert({
			trip_id: transferredTripId,
			user_id: ready.bId,
			role: "editor",
			status: "accepted",
			joined_at: new Date().toISOString(),
		});
		expect(acceptedSuccessor.error).toBeNull();
		const handover = await ready.a.rpc("transfer_trip_ownership", {
			p_trip_id: transferredTripId,
			p_new_owner_id: ready.bId,
		});
		expect(handover.error).toBeNull();

		const inheritedTrip = await ready.b.rpc("create_trip_with_owner", {
			p_title: crypto.randomUUID(),
			p_start_date: "2026-03-01",
			p_end_date: "2026-03-02",
			p_description: "",
			p_base_currency: "KRW",
			p_gphotos_album_url: "",
		});
		expect(inheritedTrip.error).toBeNull();
		const inheritedTripId = inheritedTrip.data as string;
		await fixture.trackExtraTrip(inheritedTripId);
		const inheritedMember = await ready.admin.from("trip_members").insert({
			trip_id: inheritedTripId,
			user_id: ready.aId,
			role: "editor",
			status: "accepted",
			joined_at: new Date().toISOString(),
		});
		expect(inheritedMember.error).toBeNull();
		const inheritedHandover = await ready.b.rpc("transfer_trip_ownership", {
			p_trip_id: inheritedTripId,
			p_new_owner_id: ready.aId,
		});
		expect(inheritedHandover.error).toBeNull();

		const privateExpenseId = requireSeed(await seedPrivateExpense(ready, "a"));
		const counterpartyPrivateExpenseId = requireSeed(
			await seedPrivateExpense(ready, "b"),
		);
		const counterpartyParticipant = runLocalSql(`
      begin;
      set local session_replication_role = replica;
      insert into public.expense_participants (id, expense_id, user_id, amount)
      values ('${crypto.randomUUID()}', '${counterpartyPrivateExpenseId}', '${ready.aId}', 1);
      commit;
    `);
		expect(counterpartyParticipant.succeeded).toBeTrue();
		const legacyCounterpartyPayerId = crypto.randomUUID();
		const legacyCounterpartyPayer = runLocalSql(`
      begin;
      set local session_replication_role = replica;
      insert into public.expenses (
        id, trip_id, title, total_amount, currency, fx_rate, paid_by,
        split_type, expense_date, created_by, usage_type, visibility, memo
      ) values (
        '${legacyCounterpartyPayerId}', '${ready.tripId}', 'legacy', 1, 'KRW', 1,
        '${ready.aId}', 'equal', date '2026-01-01', '${ready.bId}', 'individual',
        'private', '{}'
      );
      commit;
    `);
		expect(legacyCounterpartyPayer.succeeded).toBeTrue();
		const crossOwnerExpenseId = crypto.randomUUID();
		const crossOwnerExpense = await ready.b.from("expenses").insert({
			id: crossOwnerExpenseId,
			trip_id: ready.tripId,
			title: crypto.randomUUID(),
			total_amount: 1,
			currency: "KRW",
			fx_rate: 1,
			paid_by: ready.aId,
			split_type: "equal",
			expense_date: "2026-01-01",
			created_by: ready.bId,
			usage_type: "individual",
			visibility: "trip",
			memo: JSON.stringify({ payerType: "personal", isDeposit: false }),
		});
		expect(crossOwnerExpense.error).toBeNull();
		const participant = await ready.b.from("expense_participants").insert({
			id: crypto.randomUUID(),
			expense_id: crossOwnerExpenseId,
			user_id: ready.aId,
			amount: 1,
		});
		expect(participant.error).toBeNull();
		const receiptId = crypto.randomUUID();
		const receiptPath = `trips/${ready.tripId}/receipts/${receiptId}/receipt.jpg`;
		const counterpartyReceiptId = crypto.randomUUID();
		const counterpartyReceiptPath = `trips/${ready.tripId}/receipts/${counterpartyReceiptId}/receipt.jpg`;
		const shoppingPath = `shopping/${ready.tripId}/${crypto.randomUUID()}/item.jpg`;
		const ownedPath = `trips/${ownedTripId}/photos/${crypto.randomUUID()}/photo.jpg`;
		const receipt = await ready.a.from("receipts").insert({
			id: receiptId,
			trip_id: ready.tripId,
			expense_id: privateExpenseId,
			image_url: receiptPath,
			created_by: ready.aId,
		});
		expect(receipt.error).toBeNull();
		const counterpartyReceipt = await ready.b.from("receipts").insert({
			id: counterpartyReceiptId,
			trip_id: ready.tripId,
			expense_id: counterpartyPrivateExpenseId,
			image_url: counterpartyReceiptPath,
			created_by: ready.bId,
		});
		expect(counterpartyReceipt.error).toBeNull();
		const shopping = await ready.a.from("shopping_items").insert({
			id: crypto.randomUUID(),
			trip_id: ready.tripId,
			name: crypto.randomUUID(),
			image_url: shoppingPath,
			created_by: ready.aId,
		});
		expect(shopping.error).toBeNull();
		for (const path of [receiptPath, shoppingPath, ownedPath]) {
			const object = await ready.a.storage
				.from("trip-assets")
				.upload(path, new Uint8Array([1]));
			expect(object.error).toBeNull();
			await fixture.trackObject(path);
		}
		const counterpartyObject = await ready.b.storage
			.from("trip-assets")
			.upload(counterpartyReceiptPath, new Uint8Array([1]));
		expect(counterpartyObject.error).toBeNull();
		await fixture.trackObject(counterpartyReceiptPath);
		const personalVisit = await ready.a.rpc("create_manual_visit", {
			p_title: crypto.randomUUID(),
			p_date_precision: "unknown",
			p_start_date: null,
			p_end_date: null,
			p_destinations: [{ country_iso2: "PE", raw_label: "Lima" }],
			p_idempotency_key: crypto.randomUUID(),
		});
		expect(personalVisit.error).toBeNull();
		const preErasureResidue = await ready.admin.rpc(
			"account_erasure_queue_residue",
			{
				p_subject_id: ready.aId,
				p_owned_trip_ids: [ownedTripId],
			},
		);
		expect(preErasureResidue.error).toBeNull();
		expect(preErasureResidue.data).toBeTrue();
		const token = await accessToken(ready.a);

		// When
		const forgedSubject = await fetch(
			new Request(edgeUrl, {
				method: "POST",
				headers: {
					"content-type": "application/json",
					authorization: `Bearer ${token}`,
				},
				body: JSON.stringify({ action: "erase_account", subjectId: ready.bId }),
			}),
		);
		const anonymous = await fetch(
			new Request(edgeUrl, {
				method: "POST",
				headers: { "content-type": "application/json" },
				body: JSON.stringify({ action: "erase_account" }),
			}),
		);
		const response = await fetch(accountRequest(token));

		// Then
		expect(forgedSubject.status).toBe(400);
		expect(await forgedSubject.text()).toBe('{"error":"invalid_request"}');
		expect(anonymous.status).toBe(404);
		expect(await anonymous.text()).toBe('{"error":"not_found"}');
		expect(response.status).toBe(200);
		expect(await response.json()).toEqual({ status: "completed" });
		expect(countAccountResidue(ready.aId, ownedTripId)).toBe(
			"0|0|0|0|0|0|0|0|0|0|0|0|1",
		);
		const preservedCrossOwnerExpense = await ready.admin
			.from("expenses")
			.select("id,paid_by")
			.eq("id", crossOwnerExpenseId)
			.maybeSingle();
		expect(preservedCrossOwnerExpense.error).toBeNull();
		expect(preservedCrossOwnerExpense.data).toEqual({
			id: crossOwnerExpenseId,
			paid_by: ready.bId,
		});
		expect(
			countCounterpartyPrivateEnvelope(
				counterpartyPrivateExpenseId,
				ready.aId,
				counterpartyReceiptPath,
			),
		).toBe("1|0|1|1");
		const survivingTrip = await ready.admin
			.from("trips")
			.select("id", { count: "exact", head: true })
			.eq("id", ready.tripId);
		expect(survivingTrip.error).toBeNull();
		expect(survivingTrip.count).toBe(1);
		const preservedHandover = await ready.admin
			.from("trips")
			.select("id,created_by,trip_members!inner(user_id,role,status)")
			.eq("id", transferredTripId)
			.eq("trip_members.user_id", ready.bId)
			.single();
		expect(preservedHandover.error).toBeNull();
		expect(preservedHandover.data).toEqual({
			id: transferredTripId,
			created_by: null,
			trip_members: [
				{ user_id: ready.bId, role: "owner", status: "accepted" },
			],
		});
		const erasedInheritedTrip = await ready.admin
			.from("trips")
			.select("id", { count: "exact", head: true })
			.eq("id", inheritedTripId);
		expect(erasedInheritedTrip.error).toBeNull();
		expect(erasedInheritedTrip.count).toBe(0);
	});
});
