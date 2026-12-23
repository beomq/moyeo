import { expect, it } from "bun:test";
import { z } from "zod";
import { GlobalTripFixture } from "./global_trip_test_support";

it("only the buyer reads exact private purchase decimals on page and detail", async () => {
	const fixture = new GlobalTripFixture();
	try {
		await fixture.initialize();
		const { owner, editor, viewer, anonymous, trip } = fixture.ready();
		const scope = { p_trip_id: trip.id };
		const buyer = editor.client;
		const expected = [];
		for (const [currency, actual_minor, total_amount, fx_rate, base] of [
			["USD", "1025", "10.25", "1300.5", 13330],
			["JPY", "100", "100", "9.3001", 930],
			["USD", "100", "1", "100000.000000000001", 100000],
		] as const) {
			const item_id = crypto.randomUUID();
			const item = await owner.client.from("shopping_items").insert({
				id: item_id, trip_id: trip.id, created_by: owner.id, name: "2002", currency, target_price: "10",
			}).select("updated_at").single();
			expect(item.error).toBeNull();
			const purchase = await buyer.rpc("complete_shopping_purchase", {
				item_id, expected_updated_at: z.string().parse(item.data?.updated_at),
				actual_minor, currency, add_private: true, fx_to_base: fx_rate, request_id: crypto.randomUUID(),
			});
			expect(purchase.error).toBeNull();
			const id = z.object({ expense_id: z.uuid() }).parse(purchase.data).expense_id;
			const record = {
				id, currency, amount_base: base, private_purchase: { total_amount, fx_rate },
				visibility: "private", ledger: null, shares: [],
			};
			expected.push(record);
			const args = { ...scope, p_expense_id: id };
			const detail = await buyer.rpc("trip_expense_detail", args);
			expect(detail.error).toBeNull();
			expect(detail.data).toMatchObject(record);
			for (const other of [owner.client, viewer.client, anonymous]) {
				const denied = await other.rpc("trip_expense_detail", args);
				expect(denied.data).toBeNull();
				expect(denied.error?.code).toBe(other === anonymous ? "42501" : "P0001");
			}
		}
		for (const reader of [buyer, owner.client, viewer.client]) {
			const snapshot = await reader.rpc("trip_settlement_snapshot", scope);
			expect(snapshot.error).toBeNull();
			expect(snapshot.data).toMatchObject({
				visible_count: reader === buyer ? 3 : 0, ledger_count: 0, shared_total_minor: "0", balances: [],
			});
			const version = z.object({ revision: z.string(), viewer_revision: z.string() }).parse(snapshot.data);
			const page = await reader.rpc("trip_expense_page", {
				...scope, p_revision: version.revision, p_viewer_revision: version.viewer_revision,
			});
			expect(page.error).toBeNull();
			const rows = z.object({ rows: z.array(z.unknown()), next: z.null() }).parse(page.data).rows;
			expect(rows).toHaveLength(reader === buyer ? 3 : 0);
			if (reader === buyer) {
				for (const row of expected) expect(rows).toContainEqual(expect.objectContaining(row));
			}
			const after = await reader.rpc("trip_settlement_snapshot", scope);
			expect(after.error).toBeNull();
			expect(after.data).toEqual(snapshot.data);
		}
		const legacy = crypto.randomUUID();
		const inserted = await buyer.from("expenses").insert({
			id: legacy, trip_id: trip.id, title: "legacy", total_amount: 10, currency: "USD",
			fx_rate: 1, paid_by: editor.id, created_by: editor.id, expense_date: "2026-09-01",
			usage_type: "individual", visibility: "private",
		});
		expect(inserted.error).toBeNull();
		const old = await buyer.rpc("trip_expense_detail", { ...scope, p_expense_id: legacy });
		expect(old.error).toBeNull();
		expect(old.data).toMatchObject({ id: legacy, fx_rate: 1 });
		expect(old.data).not.toHaveProperty("private_purchase");
	} finally {
		expect(await fixture.cleanup()).toBe(0);
	}
});
