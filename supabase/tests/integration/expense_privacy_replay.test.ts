import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { z } from "../../../apps/web/node_modules/zod/index.js";
import { PrivacyFixture } from "./expense_privacy_fixture";
import { runLocalSql } from "./local_database_support";

const replaySnapshotSchema = z.object({
	visibility: z.enum(["trip", "private"]),
	audit: z.array(
		z.object({ reasonCode: z.string(), classifiedVisibility: z.string() }),
	),
	review: z.array(
		z.object({ reasonCode: z.string(), classifiedVisibility: z.string() }),
	),
	completion: z.array(
		z.object({
			migrationVersion: z.string(),
			classifiedCount: z.number(),
			privateCount: z.number(),
			reviewCount: z.number(),
			completedAt: z.string(),
		}),
	),
});

function inspectReplay(expenseId: string) {
	const result = runLocalSql(`
    select jsonb_build_object(
      'visibility', (select visibility from public.expenses where id = '${expenseId}'),
      'audit', coalesce((select jsonb_agg(jsonb_build_object(
        'reasonCode', reason_code, 'classifiedVisibility', classified_visibility
      ) order by reason_code) from private.expense_privacy_audit
        where expense_id = '${expenseId}'), '[]'::jsonb),
      'review', coalesce((select jsonb_agg(jsonb_build_object(
        'reasonCode', reason_code, 'classifiedVisibility', classified_visibility
      ) order by reason_code) from private.expense_privacy_review
        where expense_id = '${expenseId}'), '[]'::jsonb),
      'completion', (select jsonb_agg(jsonb_build_object(
        'migrationVersion', migration_version,
        'classifiedCount', classified_count,
        'privateCount', private_count,
        'reviewCount', review_count,
        'completedAt', completed_at
      ) order by migration_version) from private.expense_privacy_backfill_runs)
    );
  `);
	expect(result.succeeded).toBeTrue();
	return replaySnapshotSchema.parse(JSON.parse(result.output));
}

describe("Todo 7 post-migration backfill replay", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("preserves a canonical mobile-private row and redacted catalogs across two replays", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = crypto.randomUUID();
		const write = await ready.a.from("expenses").insert({
			id: expenseId,
			trip_id: ready.tripId,
			title: crypto.randomUUID(),
			total_amount: 1,
			currency: "KRW",
			fx_rate: 1,
			paid_by: ready.aId,
			split_type: "equal",
			expense_date: "2026-01-01",
			created_by: ready.aId,
			usage_type: "private",
			memo: JSON.stringify({
				payerType: "individual",
				usageType: "private",
				paymentType: "private",
				isDeposit: false,
				isRequest: false,
			}),
		});
		expect(write.error).toBeNull();
		const before = inspectReplay(expenseId);

		// When
		const firstReplay = runLocalSql(
			`select private.backfill_expense_privacy(array['${expenseId}']::uuid[]);`,
		);
		const afterFirst = inspectReplay(expenseId);
		const secondReplay = runLocalSql(
			`select private.backfill_expense_privacy(array['${expenseId}']::uuid[]);`,
		);
		const afterSecond = inspectReplay(expenseId);

		// Then
		expect(firstReplay.succeeded).toBeTrue();
		expect(secondReplay.succeeded).toBeTrue();
		expect(before.visibility).toBe("private");
		expect(afterFirst).toEqual(before);
		expect(afterSecond).toEqual(before);
	});
});
