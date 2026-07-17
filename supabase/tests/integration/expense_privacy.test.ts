import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { PrivacyFixture } from "./expense_privacy_fixture";

describe("expense privacy local Supabase baseline", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("creates isolated owner member and nonmember clients against fresh local status", async () => {
		// Given
		const ready = fixture.ready();

		// When
		const reads = await Promise.all([
			ready.a
				.from("expenses")
				.select("id")
				.eq("id", ready.webIndividualExpenseId),
			ready.b
				.from("expenses")
				.select("id")
				.eq("id", ready.webIndividualExpenseId),
			ready.nonmember
				.from("expenses")
				.select("id")
				.eq("id", ready.webIndividualExpenseId),
		]);

		// Then
		expect(reads.map((read) => read.error === null)).toEqual([
			true,
			true,
			true,
		]);
		expect(reads.map((read) => read.data?.length)).toEqual([1, 1, 0]);
	});
});
