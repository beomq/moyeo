import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { requireCanonicalSchema } from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";

const malformedMarkerCases = [
	["unknown payer type", { payerType: "mystery" }],
	["object deposit marker", { isDeposit: { malformed: true } }],
	["common usage marker", { usageType: "common" }],
] as const;

describe("Todo 7 private marker invariants", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it.each(
		malformedMarkerCases,
	)("rejects private insert with %s", async (_name, marker) => {
		// Given
		const ready = fixture.ready();
		await requireCanonicalSchema(ready);

		// When
		const mutation = await ready.a.from("expenses").insert({
			id: crypto.randomUUID(),
			trip_id: ready.tripId,
			title: crypto.randomUUID(),
			total_amount: 1,
			currency: "KRW",
			fx_rate: 1,
			paid_by: ready.aId,
			split_type: "equal",
			expense_date: "2026-01-01",
			created_by: ready.aId,
			usage_type: "individual",
			visibility: "private",
			memo: JSON.stringify(marker),
		});

		// Then
		expect(mutation.error).not.toBeNull();
	});
});
