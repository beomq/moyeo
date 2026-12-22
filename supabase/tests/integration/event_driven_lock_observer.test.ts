import { describe, expect, it } from "bun:test";
import { EventDrivenLockObserver } from "./event_driven_lock_observer";
import { runLocalSql } from "./local_database_support";

const OBSERVED_FUNCTION = "public.apply_trip_base_currency_change(uuid)";
const INSTRUMENTATION_ADVISORY_LOCK = "7391442820260911";

function readFunctionConfig(): string {
	const result = runLocalSql(`
		select coalesce(array_to_string(proconfig, ','), '')
		from pg_catalog.pg_proc
		where oid = '${OBSERVED_FUNCTION}'::regprocedure;
	`);
	expect(result.succeeded).toBe(true);
	return result.output;
}

function instrumentationLeaseIsFree(): boolean {
	const result = runLocalSql(`
		select pg_try_advisory_lock(${INSTRUMENTATION_ADVISORY_LOCK})
			and pg_advisory_unlock(${INSTRUMENTATION_ADVISORY_LOCK});
	`);
	expect(result.succeeded).toBe(true);
	return result.output === "t";
}

describe("event-driven lock observer instrumentation", () => {
	it("enables lock-wait logging only while open and restores it on close", async () => {
		// Given
		const original = readFunctionConfig();
		const observer = await EventDrivenLockObserver.open([OBSERVED_FUNCTION]);
		let whileOpen: string;
		try {
			whileOpen = readFunctionConfig();
		} finally {
			// When
			await observer.close();
		}

		// Then
		expect(whileOpen).toContain("log_lock_waits=on");
		expect(whileOpen).toContain("deadlock_timeout=50ms");
		expect(readFunctionConfig()).toBe(original);
	});

	it("holds the instrumentation lease while open and releases it on close", async () => {
		// Given
		const observer = await EventDrivenLockObserver.open([OBSERVED_FUNCTION]);
		let leaseFreeWhileOpen: boolean;
		try {
			leaseFreeWhileOpen = instrumentationLeaseIsFree();
		} finally {
			// When
			await observer.close();
		}

		// Then
		expect(leaseFreeWhileOpen).toBe(false);
		expect(instrumentationLeaseIsFree()).toBe(true);
	});
});
