import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { requireCanonicalSchema } from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";

describe("Todo 7 private security catalog exposure", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it.each([
		"expense_privacy_audit",
		"expense_privacy_review",
		"expense_privacy_backfill_runs",
		"trip_deletion_jobs",
		"account_erasure_jobs",
	] as const)("denies authenticated and anonymous REST access to private.%s", async (table) => {
		// Given
		const ready = fixture.ready();
		await requireCanonicalSchema(ready);

		// When
		const reads = await Promise.all([
			ready.a.schema("private").from(table).select("id"),
			ready.b.schema("private").from(table).select("id"),
			ready.anonymous.schema("private").from(table).select("id"),
		]);

		// Then
		expect(reads.map((read) => read.error !== null)).toEqual([
			true,
			true,
			true,
		]);
	});
});
