import { expect, it } from "bun:test";
import { z } from "zod";
import type { GlobalTripFixture } from "./global_trip_test_support";
import { sql, success } from "./settlement_batch_support";

export function draftRetention(current: () => GlobalTripFixture) {
	it("draft retention: opaque requests survive read and finalization exactly once", async () => {
		const { owner, editor, viewer, trip } = current().ready();
		const draft = {
			p_trip_id: trip.id, p_schedule_id: null, p_place_id: null, p_title: "점심 37",
			p_original_amount_minor: 37, p_original_currency: "USD", p_paid_by: owner.id,
			p_expense_date: "2026-09-01", p_memo: '{"note":"테라스"}', p_usage_type: "shared",
			p_participant_ids: [viewer.id], p_idempotency_key: `qa:${editor.id.toUpperCase()}:1`,
		};
		const save = (key: string) => success(owner, "save_expense_currency_draft", { ...draft, p_idempotency_key: key });
		const id = z.uuid().parse(await save(draft.p_idempotency_key));
		expect(sql(`select count(*),count(*) filter(where idempotency_key ilike '%${editor.id}%')
			from public.expense_currency_drafts where created_by='${owner.id}' and id='${id}'`)).toBe("1|0");
		const read = async () => {
			const result = await owner.client.from("expense_currency_drafts")
				.select("id,created_by,title,memo,total_amount_minor::text,currency,participant_ids,idempotency_key")
				.eq("id", id).single();
			expect(result.error).toBeNull();
			return z.object({ idempotency_key: z.string().min(1) }).passthrough().parse(result.data);
		};
		const row = await read();
		expect(row).toMatchObject({ id, created_by: owner.id, title: draft.p_title, memo: draft.p_memo,
			total_amount_minor: "37", currency: "USD", participant_ids: [viewer.id] });
		expect(await save(draft.p_idempotency_key)).toBe(id);
		expect((await owner.client.rpc("save_expense_currency_draft", { ...draft, p_title: "changed" })).error?.message)
			.toBe("idempotency_conflict");
		expect((await owner.client.rpc("save_expense_currency_draft", { ...draft, p_idempotency_key: "  " })).error?.message)
			.toBe("idempotency_key_invalid");
		// The stored text is also a valid, independent *raw* client label.
		const other = z.uuid().parse(await save(row.idempotency_key));
		expect(other).not.toBe(id);
		expect(await read()).toEqual(row);
		const fx = { p_base_amount_minor: 481, p_fx_to_base: 1300, p_fx_kind: "manual_actual",
			p_provider: null, p_quoted_at: null, p_rate_date: null, p_fetched_at: null, p_participant_amounts_minor: [481] };
		const finalize = () => success(owner, "finalize_expense_currency_draft", { p_draft_id: id, ...fx });
		const expenseId = z.uuid().parse(await finalize());
		expect(await finalize()).toBe(expenseId);
		expect(await success(owner, "create_expense_v2", { ...draft, ...fx })).toBe(expenseId);
		expect(sql(`select count(*),sum(l.original_amount_minor),sum(l.base_amount_minor),
			count(*) filter(where e.id='${expenseId}' and e.title='점심 37' and e.memo='{"note":"테라스"}'
				and r.created_by=e.created_by and r.idempotency_key=encode(sha256(uuid_send(e.created_by)
				||convert_to('${draft.p_idempotency_key}','UTF8')),'hex') and f.draft_id='${id}')
			from public.expenses e join public.expense_currency_ledger l on l.expense_id=e.id
			left join private.currency_expense_idempotency r on r.expense_id=e.id
			left join private.currency_draft_finalizations f on f.expense_id=e.id
			where e.trip_id='${trip.id}'`)).toBe("1|37|481|1");
		expect(sql(`select id from public.expense_currency_drafts where trip_id='${trip.id}'`)).toBe(other);
	});
}
