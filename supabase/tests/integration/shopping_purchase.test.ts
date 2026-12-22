import { afterEach, beforeEach, expect, it } from "bun:test";
import { z } from "zod";
import {
	GlobalTripFixture, LocalSqlSession, runLocalSql, waitForBlockedTransactions,
	type ReadyGlobalTripFixture,
} from "./global_trip_test_support";

const rpc = "complete_shopping_purchase";
let fixture: GlobalTripFixture;
let f: ReadyGlobalTripFixture;
beforeEach(async () => {
	fixture = new GlobalTripFixture();
	await fixture.initialize();
	f = fixture.ready();
}, 60_000);
afterEach(async () => {
	expect(await fixture.cleanup()).toBe(0);
}, 60_000);

function sql(statement: string) {
	const result = runLocalSql(statement);
	expect(result.succeeded).toBe(true);
	return result.output;
}

async function purchase(currency = "USD") {
	const item_id = crypto.randomUUID();
	const added = await f.owner.client.from("shopping_items").insert({
		id: item_id, created_by: f.owner.id, trip_id: f.trip.id, name: "초콜릿", currency, target_price: "10",
	}).select("updated_at").single();
	expect(added.error).toBeNull();
	return {
		item_id, currency, expected_updated_at: z.string().parse(added.data?.updated_at),
		actual_minor: "1025", add_private: true, fx_to_base: "1300.5", request_id: crypto.randomUUID(),
	};
}

async function snapshot() {
	const result = await f.editor.client.rpc("trip_settlement_snapshot", { p_trip_id: f.trip.id });
	expect(result.error).toBeNull();
	return z.object({ balances: z.array(z.unknown()), shared_total_minor: z.string() }).parse(result.data);
}

it("private-only-once: lost reply, conflict, recheck, private RLS and precise amounts", async () => {
	const { editor, owner, viewer, trip } = f;
	const args = await purchase();
	const before = await snapshot();
	const dropped = await editor.client.rpc(rpc, args);
	expect(dropped.error).toBeNull();
	const retry = await editor.client.rpc(rpc, { ...args, fx_to_base: "1300.50" });
	expect(retry.error).toBeNull();
	expect(retry.data).toEqual(dropped.data);
	const ack = z.object({ expense_id: z.uuid(), updated_at: z.string() }).parse(retry.data);
	expect(retry.data).toEqual({ ...ack, created: true, buyer: editor.id, item_id: args.item_id,
		trip_id: trip.id, request_id: args.request_id, is_purchased: true, currency: "USD", actual_minor: "1025" });
	expect((await editor.client.rpc(rpc, { ...args, actual_minor: "1026" })).error?.message).toBe("idempotency_conflict");
	expect((await editor.client.rpc(rpc, { ...args, request_id: crypto.randomUUID() })).error?.message).toBe("stale");
	expect(await snapshot()).toEqual(before);
	expect(before).toEqual({ balances: [], shared_total_minor: "0" });
	for (const reader of [owner, viewer]) {
		const shared = await reader.client.from("shopping_items").select("*").eq("id", args.item_id).single();
		expect(shared.error).toBeNull();
		expect(shared.data).toEqual({
			id: args.item_id, trip_id: trip.id, created_by: owner.id, currency: "USD", name: "초콜릿",
			category: "etc", image_url: null, memo: null, target_price: 10, actual_price: 10.25,
			is_purchased: true, created_at: expect.any(String), updated_at: ack.updated_at,
		});
		const other = await reader.client.from("expenses").select("*").eq("trip_id", trip.id);
		expect(other.error).toBeNull();
		expect(other.data).toEqual([]);
	}
	const unchecked = await viewer.client.from("shopping_items").update({ is_purchased: false })
		.eq("id", args.item_id).eq("updated_at", ack.updated_at).select("updated_at").single();
	expect(unchecked.error).toBeNull();
	const next = { ...args, expected_updated_at: z.string().parse(unchecked.data?.updated_at), request_id: crypto.randomUUID() };
	expect(next.expected_updated_at).not.toBe(ack.updated_at);
	const recheck = await editor.client.rpc(rpc, next);
	expect(recheck.error).toBeNull();
	expect(recheck.data).toMatchObject({ created: false, expense_id: ack.expense_id });
	const costs = await editor.client.from("expenses").select("id,paid_by,created_by,visibility,total_amount,fx_rate,amount_base")
		.eq("trip_id", trip.id);
	expect(costs.error).toBeNull();
	expect(costs.data).toEqual([{ id: ack.expense_id, created_by: editor.id, paid_by: editor.id,
		visibility: "private", total_amount: 10.25, fx_rate: 1300.5, amount_base: 13330 }]);
	expect(sql(`select count(*) from private.shopping_costs where item_id='${args.item_id}'`)).toBe("1");
});

for (const add_private of [false, true]) {
	it(`rollback-purchase: nil request leaves no writes (private=${add_private})`, async () => {
		const args = await purchase();
		const response = await f.editor.client.rpc(rpc, {
			...args, add_private, fx_to_base: add_private ? args.fx_to_base : null,
			request_id: "00000000-0000-0000-0000-000000000000",
		});
		const state = sql(`select is_purchased,actual_price,updated_at='${args.expected_updated_at}',
			(select count(*) from public.expenses where trip_id='${f.trip.id}'),
			(select count(*) from private.shopping_costs where item_id='${args.item_id}'),
			(select count(*) from private.settlement_commands where trip_id='${f.trip.id}')
			from public.shopping_items where id='${args.item_id}'`);
		expect([response.error?.message, state]).toEqual(["invalid_command", "f||t|0|0|0"]);
		expect(response.data).toBeNull();
	});
}

it("rollback-purchase: zero affected rows, revoked authorization, malformed money and wrong account", async () => {
	const { editor, trip, viewer, outsider, anonymous, admin } = f;
	const args = await purchase();
	for (const client of [viewer.client, outsider.client, anonymous, admin]) {
		const response = await client.rpc(rpc, args);
		expect(response.error).not.toBeNull();
		expect(response.data).toBeNull();
	}
	for (const patch of [
		{ currency: "KRW" }, { actual_minor: "0" }, { actual_minor: "-1" }, { actual_minor: null },
		{ actual_minor: "10.25" }, { actual_minor: "9223372036854775808" }, { fx_to_base: null },
		{ fx_to_base: "0" }, { fx_to_base: "NaN" }, { fx_to_base: "1e2" }, { fx_to_base: "1.1234567890123" },
		{ expected_updated_at: null }, { request_id: null }, { add_private: false },
	]) {
		expect((await editor.client.rpc(rpc, { ...args, ...patch })).error).not.toBeNull();
	}
	const role = (status: string) => sql(`update public.trip_members set status='${status}'
		where user_id='${editor.id}' and trip_id='${trip.id}' returning status`);
	expect(role("pending")).toBe("pending");
	expect((await editor.client.rpc(rpc, args)).error).not.toBeNull();
	expect(role("accepted")).toBe("accepted");
	expect((await editor.client.from("shopping_items").update({ is_purchased: true })
		.eq("id", args.item_id)).error?.message).toBe("purchase_rpc_required");
	for (const [table, action, error] of [
		["public.expenses", "insert", "expense_create_failed"],
		["public.shopping_items", "update", "purchase_not_saved"],
		["private.shopping_costs", "insert", "link_not_saved"],
	]) {
		sql(`create function private.skip_purchase_test() returns trigger language plpgsql as $$begin return null; end$$;
			create trigger skip_purchase before ${action} on ${table} for each row execute function private.skip_purchase_test()`);
		try {
			expect((await editor.client.rpc(rpc, args)).error?.message).toBe(error);
		} finally {
			sql(`drop trigger skip_purchase on ${table}; drop function private.skip_purchase_test()`);
		}
		expect(sql(`select is_purchased,actual_price,updated_at='${args.expected_updated_at}',
			(select count(*) from public.expenses where trip_id='${trip.id}'),
			(select count(*) from private.settlement_commands where trip_id='${trip.id}')
			from public.shopping_items where id='${args.item_id}'`)).toBe("f||t|0|0");
	}
	expect((await editor.client.rpc(rpc, args)).error).toBeNull();
	expect(role("pending")).toBe("pending");
	expect((await editor.client.rpc(rpc, args)).error).not.toBeNull();
});

it("private-only-once: viewer purchase only, exact SQL grants and RLS", async () => {
	const args = await purchase();
	const response = await f.viewer.client.rpc(rpc, { ...args, add_private: false, fx_to_base: null,
		actual_minor: "9007199254740993" });
	expect(response.error).toBeNull();
	expect(response.data).toMatchObject({ created: false, expense_id: null, actual_minor: "9007199254740993" });
	const row = await f.owner.client.from("shopping_items").select("actual_price::text").eq("id", args.item_id).single();
	expect(row.error).toBeNull();
	expect(row.data).toEqual({ actual_price: "90071992547409.93" });
	expect(sql(`select count(*) from public.expenses where trip_id='${f.trip.id}'`)).toBe("0");
	expect(sql(`select rolname,rolsuper,rolbypassrls,rolcanlogin,rolinherit,proconfig,
		has_function_privilege('authenticated',p.oid,'execute'),has_function_privilege('anon',p.oid,'execute'),
		has_function_privilege('service_role',p.oid,'execute'),has_table_privilege('authenticated','private.shopping_costs','select'),
		has_column_privilege(rolname,'public.shopping_items','name','update'),
		has_table_privilege(rolname,'public.expenses','insert')
		from pg_proc p join pg_roles r on p.proowner=r.oid where proname='complete_shopping_purchase'`))
		.toBe("shopping_writer_20261221|f|f|f|f|{search_path=pg_catalog}|t|f|f|f|f|f");
	expect(sql(`begin; set local role shopping_writer_20261221; select row_security_active('public.trip_members'),
		row_security_active('public.shopping_items'),row_security_active('private.shopping_costs'),
		row_security_active('public.trips'),row_security_active('public.currency_catalog'); rollback;`)).toBe("t|t|t|t|t");
	expect(runLocalSql(`begin; set local role authenticated; select public.${rpc}('${args.item_id}',
		'${args.expected_updated_at}','1025','USD',true,'1300.5','${args.request_id}'); rollback;`).succeeded).toBe(false);
});

it("rollback-purchase: concurrent buyers actually block, only the winner pays", async () => {
	const args = await purchase();
	const session = await LocalSqlSession.open();
	try {
		await session.send(`begin; set local role authenticated; set local request.jwt.claim.sub='${f.editor.id}';
			select 'PID:'||pg_backend_pid();
			select 'FIRST:'||(public.${rpc}('${args.item_id}','${args.expected_updated_at}',
			'1025','USD',true,'1300.5','${args.request_id}')->>'buyer');`);
		const first = await session.waitFor(/^FIRST:([0-9a-f-]+)$/m);
		expect(first.match[1]).toBe(f.editor.id);
		const pid = z.coerce.number().int().positive().parse(first.output.match(/PID:(\d+)/)?.[1]);
		const second = Promise.resolve(f.owner.client.rpc(rpc, args));
		try {
			expect(await waitForBlockedTransactions(pid, 1)).toHaveLength(1);
			await session.close(true);
			expect((await second).error?.message).toBe("stale");
		} finally {
			await session.close();
			await second;
		}
		expect(sql(`select paid_by from public.expenses where trip_id='${f.trip.id}'`)).toBe(f.editor.id);
	} finally {
		await session.close();
	}
});

it("rollback-purchase: mobile preconditions and private link lifetime", async () => {
	const { owner, editor, trip } = f;
	const args = await purchase("KRW");
	const same = { ...args, fx_to_base: "1" };
	expect((await editor.client.rpc(rpc, args)).error?.message).toBe("invalid_rate");
	const submit = (viewer: string, base: string, expectedTrip: string) =>
		editor.client.rpc(rpc, same).setHeader("x-shopping-viewer", viewer)
			.setHeader("x-shopping-trip", expectedTrip).setHeader("x-shopping-base", base);
	expect((await submit(owner.id, "KRW", trip.id)).error?.message).toBe("not_authenticated");
	expect((await submit(editor.id, "USD", trip.id)).error?.message).toBe("stale");
	expect((await submit(editor.id, "KRW", f.outsiderTrip.id)).error?.message).toBe("item_not_found");
	const first = await submit(editor.id, "KRW", trip.id);
	expect(first.error).toBeNull();
	const id = z.uuid().parse(first.data.expense_id);
	expect((await editor.client.from("expenses").delete().eq("id", id).select("id")).data).toEqual([{ id }]);
	expect(sql(`select count(*) from private.shopping_costs where item_id='${args.item_id}'`)).toBe("0");
	const changed = await owner.client.from("shopping_items").update({ is_purchased: false })
		.eq("id", args.item_id).select("updated_at").single();
	expect(changed.error).toBeNull();
	const second = await editor.client.rpc(rpc, { ...same, request_id: crypto.randomUUID(),
		expected_updated_at: z.string().parse(changed.data?.updated_at) });
	expect(second.error).toBeNull();
	expect(second.data.created).toBe(true);
	expect(z.uuid().parse(second.data.expense_id)).not.toBe(id);
	expect(sql(`select amount_base from public.expenses where trip_id='${trip.id}'`)).toBe("1025.0000");
});
