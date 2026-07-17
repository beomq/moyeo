import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	requireCanonicalSchema,
	requireSeed,
	seedDepositRequest,
} from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";
import { runLocalSql } from "./local_database_support";

describe("Todo 7 deposit and lifecycle authorization", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("allows the requested payer to mark a deposit request sent", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedDepositRequest(ready));

		// When
		const mutation = await ready.a.rpc("update_deposit_request_status", {
			p_expense_id: expenseId,
			p_status: "sent",
		});

		// Then
		expect(mutation.error).toBeNull();
	});

	it("allows the request creator to complete a sent deposit request", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedDepositRequest(ready));
		const sent = await ready.a.rpc("update_deposit_request_status", {
			p_expense_id: expenseId,
			p_status: "sent",
		});
		expect(sent.error).toBeNull();

		// When
		const mutation = await ready.b.rpc("update_deposit_request_status", {
			p_expense_id: expenseId,
			p_status: "completed",
		});

		// Then
		expect(mutation.error).toBeNull();
	});

	it("denies an unrelated trip member deposit status update", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedDepositRequest(ready));

		// When
		const mutation = await ready.c.rpc("update_deposit_request_status", {
			p_expense_id: expenseId,
			p_status: "sent",
		});

		// Then
		expect(mutation.error).not.toBeNull();
	});

	it("rejects malformed deposit status", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedDepositRequest(ready));

		// When
		const mutation = await ready.a.rpc("update_deposit_request_status", {
			p_expense_id: expenseId,
			p_status: "unknown",
		});

		// Then
		expect(mutation.error).not.toBeNull();
	});

	it("allows only the accepted trip owner to request deletion", async () => {
		// Given
		const ready = fixture.ready();
		await requireCanonicalSchema(ready);
		const key = crypto.randomUUID();

		// When
		const requests = await Promise.all([
			ready.b.rpc("request_trip_deletion", {
				p_trip_id: ready.tripId,
				p_idempotency_key: key,
			}),
			ready.a.rpc("request_trip_deletion", {
				p_trip_id: ready.tripId,
				p_idempotency_key: key,
			}),
			ready.c.rpc("request_trip_deletion", {
				p_trip_id: ready.tripId,
				p_idempotency_key: key,
			}),
			ready.nonmember.rpc("request_trip_deletion", {
				p_trip_id: ready.tripId,
				p_idempotency_key: key,
			}),
			ready.anonymous.rpc("request_trip_deletion", {
				p_trip_id: ready.tripId,
				p_idempotency_key: key,
			}),
		]);

		// Then
		expect(requests.map((request) => request.error === null)).toEqual([
			true,
			false,
			false,
			false,
			false,
		]);
	});

	it("returns the same owner deletion request for an idempotency key", async () => {
		// Given
		const ready = fixture.ready();
		await requireCanonicalSchema(ready);
		const key = crypto.randomUUID();
		const first = await ready.b.rpc("request_trip_deletion", {
			p_trip_id: ready.tripId,
			p_idempotency_key: key,
		});
		expect(first.error).toBeNull();

		// When
		const second = await ready.b.rpc("request_trip_deletion", {
			p_trip_id: ready.tripId,
			p_idempotency_key: key,
		});

		// Then
		expect(second.error).toBeNull();
		expect(second.data).toEqual(first.data);
	});

	it("resumes the exact owner terminal deletion request after the trip has been removed", async () => {
		// Given
		const ready = fixture.ready();
		await requireCanonicalSchema(ready);
		const key = crypto.randomUUID();
		const first = await ready.b.rpc("request_trip_deletion", {
			p_trip_id: ready.tripId,
			p_idempotency_key: key,
		});
		expect(first.error).toBeNull();
		if (typeof first.data !== "string") {
			throw new TypeError("trip_deletion_job_missing");
		}
		const completed = runLocalSql(`
      update private.trip_deletion_jobs
      set status = 'completed'
      where id = '${first.data}';
    `);
		expect(completed.succeeded).toBeTrue();
		const deletion = await ready.admin
			.from("trips")
			.delete()
			.eq("id", ready.tripId);
		expect(deletion.error).toBeNull();

		// When
		const resumed = await ready.b.rpc("request_trip_deletion", {
			p_trip_id: ready.tripId,
			p_idempotency_key: key,
		});

		// Then
		expect(resumed.error).toBeNull();
		expect(resumed.data).toEqual(first.data);
	});
});
