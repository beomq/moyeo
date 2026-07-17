import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { PrivacyFixture } from "./expense_privacy_fixture";
import { runLocalSql } from "./local_database_support";

describe("Todo 7 account erasure enqueue", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("returns one stable pending job for repeated subject requests", () => {
		// Given
		const subjectId = fixture.ready().aId;

		// When
		const result = runLocalSql(`
      select private.request_account_erasure('${subjectId}');
      select private.request_account_erasure('${subjectId}');
      select count(*) from private.account_erasure_jobs
        where subject_id = '${subjectId}' and status = 'pending';
    `);
		const [firstId, secondId, count] = result.output.split("\n");

		// Then
		expect(result.succeeded).toBeTrue();
		expect(firstId).toBe(secondId);
		expect(count).toBe("1");
	});
});
