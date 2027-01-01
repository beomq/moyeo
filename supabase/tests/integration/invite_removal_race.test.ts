import { afterAll, beforeAll, expect, it } from "bun:test";
import { LocalSqlSession } from "./global_trip_test_support";
import { runLocalSql } from "./local_database_support";

const trip = crypto.randomUUID();
const owner = crypto.randomUUID();
const person = crypto.randomUUID();
const returning = crypto.randomUUID();
const links = ["first", "second", "third"].map((name) => `race-${name}-${crypto.randomUUID()}`);

function sql(statement: string): string {
	const result = runLocalSql(statement);
	if (!result.succeeded) throw new TypeError("invite_race_sql_failed");
	return result.output;
}

function actAs(user: string): string {
	return `set local role authenticated; select set_config('request.jwt.claim.sub', '${user}', true);`;
}

beforeAll(() => {
	sql(`
		begin;
		insert into auth.users (id, email) values
			('${owner}', '${owner}@example.invalid'), ('${person}', '${person}@example.invalid'),
			('${returning}', '${returning}@example.invalid');
		insert into public.trips (id, title, start_date, end_date, base_currency, created_by)
			values ('${trip}', 'invite race fixture', '2026-01-01', '2026-01-02', 'KRW', '${owner}');
		insert into public.trip_members (trip_id, user_id, role, status, joined_at)
			values ('${trip}', '${owner}', 'owner', 'accepted', now());
		insert into public.trip_invites (trip_id, token, role, created_by)
			select '${trip}', token, 'editor', '${owner}' from unnest(array['${links.join("','")}']) link(token);
		commit;
	`);
});

afterAll(() => {
	sql(`
		delete from public.trips where id = '${trip}';
		delete from auth.users where id in ('${owner}', '${person}', '${returning}');
	`);
});

it("an acceptance under way does not write back a person removed meanwhile", async () => {
	const ahead = await LocalSqlSession.open();
	const late = await LocalSqlSession.open();
	try {
		await ahead.send(`begin; ${actAs(person)} select 'JOINED:' || public.accept_trip_invite('${links[0]}');`);
		await ahead.waitFor(new RegExp(`^JOINED:${trip}$`, "m"));

		// The late one has read that there is no member, and waits for the one ahead.
		await late.send(`\\set ON_ERROR_STOP off
			select 'PID:' || pg_backend_pid();
			begin; ${actAs(person)} select public.accept_trip_invite('${links[1]}');
			\\echo ENDED :SQLSTATE
			commit;
			\\echo CLOSED`);
		const pid = (await late.waitFor(/^PID:(\d+)$/m)).match[1];
		const deadline = Date.now() + 10_000;
		while (sql(`select cardinality(pg_blocking_pids(${pid})) > 0`) !== "t") {
			if (Date.now() > deadline) throw new TypeError("late_acceptance_not_waiting");
		}

		await ahead.send(`${actAs(owner)}
			delete from public.trip_members where trip_id = '${trip}' and user_id = '${person}' returning 'REMOVED';
			commit; \\echo COMMITTED`);
		await ahead.waitFor(/^REMOVED$[\s\S]*^COMMITTED$/m);

		expect((await late.waitFor(/^ENDED (\w+)$/m)).match[1]).toBe("P0001");
		await late.waitFor(/^CLOSED$/m);
		expect(sql(`select count(*) from public.trip_members where trip_id = '${trip}' and user_id = '${person}'`)).toBe("0");
	} finally {
		await ahead.close();
		await late.close();
	}
});

it("removing one person and another coming back do not block each other", async () => {
	// The person was told once already that the other one had come.
	sql(`
		insert into public.trip_members (trip_id, user_id, role, status, joined_at)
			values ('${trip}', '${person}', 'editor', 'accepted', now());
		insert into public.notifications (trip_id, user_id, type, title, dedupe_key, named_user_id)
			values ('${trip}', '${person}', 'member_join', 'told', 'member_join:${trip}:${returning}', '${returning}');
	`);
	const coming = await LocalSqlSession.open();
	const removal = await LocalSqlSession.open();
	try {
		await coming.send(`begin; select private.lock_trip_membership('${trip}'); select 'LOCKED';`);
		await coming.waitFor(/^LOCKED$/m);

		await removal.send(`\\set ON_ERROR_STOP off
			select 'PID:' || pg_backend_pid();
			begin; ${actAs(owner)}
			delete from public.trip_members where trip_id = '${trip}' and user_id = '${person}';
			\\echo ENDED :SQLSTATE
			commit;`);
		const pid = (await removal.waitFor(/^PID:(\d+)$/m)).match[1];
		const deadline = Date.now() + 10_000;
		while (sql(`select cardinality(pg_blocking_pids(${pid})) > 0`) !== "t") {
			if (Date.now() > deadline) throw new TypeError("removal_not_waiting");
		}

		await coming.send(`${actAs(returning)} select 'JOINED:' || public.accept_trip_invite('${links[2]}'); commit;`);
		await coming.waitFor(new RegExp(`^JOINED:${trip}$`, "m"));

		expect((await removal.waitFor(/^ENDED (\w+)$/m)).match[1]).toBe("00000");
	} finally {
		await coming.close();
		await removal.close();
	}
});
