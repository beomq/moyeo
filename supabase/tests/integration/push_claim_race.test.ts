import { afterAll, beforeAll, expect, it } from "bun:test";
import { LocalSqlSession } from "./global_trip_test_support";
import { runLocalSql } from "./local_database_support";

const trip = crypto.randomUUID();
const owner = crypto.randomUUID();
const person = crypto.randomUUID();

function sql(statement: string): string {
	const result = runLocalSql(statement);
	if (!result.succeeded) throw new TypeError("push_claim_race_sql_failed");
	return result.output;
}

function askTenTimes(): void {
	sql(`
		begin;
		select set_config('request.jwt.claim.sub', '${owner}', true);
		insert into public.expenses (trip_id, title, total_amount, currency, fx_rate, paid_by, expense_date, created_by, usage_type, memo)
			select '${trip}', 'asked', 1000, 'KRW', 1, '${person}', '2026-01-01', '${owner}', 'shared',
				'{"isDeposit":true,"isRequest":true}' from generate_series(1, 10);
		commit;
	`);
}

beforeAll(() => {
	sql(`
		begin;
		insert into auth.users (id, email) values
			('${owner}', '${owner}@example.invalid'), ('${person}', '${person}@example.invalid');
		insert into public.trips (id, title, start_date, end_date, base_currency, created_by)
			values ('${trip}', 'push claim fixture', '2026-01-01', '2026-01-02', 'KRW', '${owner}');
		insert into public.trip_members (trip_id, user_id, role, status, joined_at) values
			('${trip}', '${owner}', 'owner', 'accepted', now()), ('${trip}', '${person}', 'editor', 'accepted', now());
		insert into public.push_subscriptions (user_id, endpoint, auth, p256dh)
			values ('${person}', 'race-${person}', 'fcm', 'fcm');
		update public.notifications set pushed_at = now() - interval '1 day' where trip_id = '${trip}';
		commit;
	`);
});

afterAll(() => {
	sql(`
		delete from public.trips where id = '${trip}';
		delete from auth.users where id in ('${owner}', '${person}');
	`);
});

it("two calls at one moment stay within the limit of one phone together", async () => {
	const claim = `select 'CLAIMED:' || count(*) from public.claim_trip_pushes('${owner}', '${trip}');`;
	const first = await LocalSqlSession.open();
	const second = await LocalSqlSession.open();
	try {
		askTenTimes();
		await first.send(`begin; ${claim}`);
		expect((await first.waitFor(/^CLAIMED:(\d+)$/m)).match[1]).toBe("10");

		askTenTimes();
		await second.send(`select 'PID:' || pg_backend_pid(); ${claim}`);
		const pid = (await second.waitFor(/^PID:(\d+)$/m)).match[1];
		const deadline = Date.now() + 10_000;
		while (sql(`select cardinality(pg_blocking_pids(${pid})) > 0`) !== "t") {
			if (Date.now() > deadline) throw new TypeError("second_claim_not_waiting");
		}
		await first.send("commit;");

		expect((await second.waitFor(/^CLAIMED:(\d+)$/m)).match[1]).toBe("0");
		expect(sql(`select count(*) from public.notifications where trip_id = '${trip}' and pushed_at is null`)).toBe("10");
	} finally {
		await first.close();
		await second.close();
	}
});
