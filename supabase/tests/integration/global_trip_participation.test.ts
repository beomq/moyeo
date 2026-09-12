import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import type { SupabaseClient } from "@supabase/supabase-js";
import { EventDrivenLockObserver } from "./event_driven_lock_observer";
import {
	GLOBAL_TRIP_TEST_DATA,
	GlobalTripFixture,
	LocalSqlSession,
	type ReadyGlobalTripFixture,
} from "./global_trip_test_support";

type ParticipationContext = {
	readonly stopId: string;
	readonly scheduleId: string;
};

function requireUuid(value: unknown, stage: string): string {
	if (typeof value !== "string") {
		throw new TypeError(`global_trip_participation_${stage}_missing_uuid`);
	}
	return value;
}

function expectSuccess<T extends { error: unknown }>(result: T): T {
	expect(result.error).toBeNull();
	return result;
}

async function createParticipationContext(
	ready: ReadyGlobalTripFixture,
): Promise<ParticipationContext> {
	const tripDates = await ready.admin
		.from("trips")
		.update({ start_date: "2026-06-01", end_date: "2026-06-10" })
		.eq("id", ready.trip.id);
	expectSuccess(tripDates);

	const destination = await ready.owner.client.rpc(
		"confirm_destination_identity",
		{
			p_trip_id: ready.trip.id,
			p_city_id: null,
			p_country_iso2: GLOBAL_TRIP_TEST_DATA.locations.zurich.countryIso2,
			p_provider_place_id: null,
			p_raw_label: `${GLOBAL_TRIP_TEST_DATA.locations.zurich.cityName}-${crypto.randomUUID()}`,
			p_manual_timezone: GLOBAL_TRIP_TEST_DATA.locations.zurich.timezone,
			p_resolution_source: "manual",
		},
	);
	expectSuccess(destination);
	const destinationId = requireUuid(destination.data, "destination");

	const existingPositions = await ready.admin
		.from("trip_stops")
		.select("position")
		.eq("trip_id", ready.trip.id)
		.order("position", { ascending: false })
		.limit(1);
	expectSuccess(existingPositions);
	const nextPosition = (existingPositions.data?.[0]?.position ?? -1) + 1;

	const stop = await ready.owner.client.rpc("upsert_trip_stop", {
		p_stop_id: null,
		p_trip_id: ready.trip.id,
		p_destination_id: destinationId,
		p_position: nextPosition,
		p_local_start_date: "2026-06-04",
		p_local_end_date: "2026-06-04",
		p_timezone: GLOBAL_TRIP_TEST_DATA.locations.zurich.timezone,
		p_visit_kind: "visit",
	});
	expectSuccess(stop);
	const stopId = requireUuid(stop.data?.id, "stop");

	const scheduleId = crypto.randomUUID();
	const legacySchedule = await ready.admin.from("schedules").insert({
		id: scheduleId,
		trip_id: ready.trip.id,
		title: `09:00-event-${ready.runId}`,
		start_at: "2026-06-04T07:00:00.000Z",
		end_at: "2026-06-04T08:00:00.000Z",
		created_by: ready.owner.id,
		status: "confirmed",
	});
	expectSuccess(legacySchedule);

	const schedule = await ready.editor.client.rpc("upsert_schedule_context", {
		p_schedule_id: scheduleId,
		p_trip_id: ready.trip.id,
		p_stop_id: stopId,
		p_departure_stop_id: null,
		p_arrival_stop_id: null,
		p_local_start_date: "2026-06-04",
		p_local_start_time: "09:00:00",
		p_timezone: GLOBAL_TRIP_TEST_DATA.locations.zurich.timezone,
		p_start_at: "2026-06-04T07:00:00.000Z",
		p_local_end_date: "2026-06-04",
		p_local_end_time: "10:00:00",
		p_end_timezone: GLOBAL_TRIP_TEST_DATA.locations.zurich.timezone,
		p_end_at: "2026-06-04T08:00:00.000Z",
		p_status: "confirmed",
	});
	expectSuccess(schedule);

	return { stopId, scheduleId };
}

async function setStopAttendance(
	client: SupabaseClient,
	stopId: string,
	status: "planned" | "attending" | "declined",
	joinLocalTime: string | null = null,
) {
	return client.rpc("set_my_stop_attendance", {
		p_stop_id: stopId,
		p_status: status,
		p_join_local_date: joinLocalTime === null ? null : "2026-06-04",
		p_join_local_time: joinLocalTime,
		p_leave_local_date: null,
		p_leave_local_time: null,
		p_timezone:
			joinLocalTime === null
				? null
				: GLOBAL_TRIP_TEST_DATA.locations.zurich.timezone,
	});
}

async function setScheduleAttendance(
	client: SupabaseClient,
	scheduleId: string,
	status: "planned" | "attending" | "declined",
) {
	return client.rpc("set_my_schedule_attendance", {
		p_schedule_id: scheduleId,
		p_status: status,
	});
}

describe("global trip participation", () => {
	const fixture = new GlobalTripFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("does not infer attendance from accepted membership or joined_at", async () => {
		const ready = fixture.ready();
		const context = await createParticipationContext(ready);

		const [memberships, stopAttendance, scheduleAttendance] = await Promise.all([
			ready.admin
				.from("trip_members")
				.select("user_id,status,joined_at")
				.eq("trip_id", ready.trip.id)
				.order("user_id"),
			ready.admin
				.from("stop_attendance")
				.select("user_id")
				.eq("stop_id", context.stopId),
			ready.admin
				.from("schedule_attendance")
				.select("user_id")
				.eq("schedule_id", context.scheduleId),
		]);

		expect(memberships.error).toBeNull();
		expect(memberships.data).toHaveLength(3);
		expect(
			memberships.data?.every(
				(member) => member.status === "accepted" && member.joined_at !== null,
			),
		).toBeTrue();
		expect(stopAttendance.error).toBeNull();
		expect(stopAttendance.data).toEqual([]);
		expect(scheduleAttendance.error).toBeNull();
		expect(scheduleAttendance.data).toEqual([]);
	});

	it("allows owner, editor, and viewer to record and read self attendance while hiding it from outsiders", async () => {
		const ready = fixture.ready();
		const context = await createParticipationContext(ready);

		const writes = await Promise.all([
			setStopAttendance(ready.owner.client, context.stopId, "attending", "18:00:00"),
			setStopAttendance(ready.editor.client, context.stopId, "planned"),
			setStopAttendance(ready.viewer.client, context.stopId, "declined"),
			setScheduleAttendance(ready.owner.client, context.scheduleId, "attending"),
			setScheduleAttendance(ready.editor.client, context.scheduleId, "planned"),
			setScheduleAttendance(ready.viewer.client, context.scheduleId, "declined"),
		]);
		expect(writes.map(({ error }) => error)).toEqual([
			null,
			null,
			null,
			null,
			null,
			null,
		]);

		const memberReads = await Promise.all(
			[ready.owner, ready.editor, ready.viewer].map((actor) =>
				actor.client
					.from("stop_attendance")
					.select("user_id,status,join_local_date,join_local_time,timezone")
					.eq("stop_id", context.stopId)
					.order("user_id"),
			),
		);
		for (const read of memberReads) {
			expect(read.error).toBeNull();
			expect(read.data).toHaveLength(3);
		}
		const sharedScheduleAttendance = await ready.viewer.client
			.from("schedule_attendance")
			.select("user_id,status")
			.eq("schedule_id", context.scheduleId)
			.order("user_id");
		expect(sharedScheduleAttendance.error).toBeNull();
		expect(sharedScheduleAttendance.data).toHaveLength(3);
		expect(
			sharedScheduleAttendance.data?.find(
				(row) => row.user_id === ready.owner.id,
			),
		).toEqual({ user_id: ready.owner.id, status: "attending" });
		const ownerRow = memberReads[0].data?.find(
			(row) => row.user_id === ready.owner.id,
		);
		expect(ownerRow).toEqual({
			user_id: ready.owner.id,
			status: "attending",
			join_local_date: "2026-06-04",
			join_local_time: "18:00:00",
			timezone: GLOBAL_TRIP_TEST_DATA.locations.zurich.timezone,
		});

		const scheduleRead = await ready.viewer.client
			.from("schedules")
			.select("local_start_date,local_start_time,timezone")
			.eq("id", context.scheduleId)
			.single();
		expect(scheduleRead.error).toBeNull();
		expect(scheduleRead.data).toEqual({
			local_start_date: "2026-06-04",
			local_start_time: "09:00:00",
			timezone: GLOBAL_TRIP_TEST_DATA.locations.zurich.timezone,
		});

		const [outsiderStopRead, outsiderScheduleRead, anonymousStopRead] =
			await Promise.all([
				ready.outsider.client
					.from("stop_attendance")
					.select("user_id")
					.eq("stop_id", context.stopId),
				ready.outsider.client
					.from("schedule_attendance")
					.select("user_id")
					.eq("schedule_id", context.scheduleId),
				ready.anonymous
					.from("stop_attendance")
					.select("user_id")
					.eq("stop_id", context.stopId),
			]);
		expect(outsiderStopRead.error).toBeNull();
		expect(outsiderStopRead.data).toEqual([]);
		expect(outsiderScheduleRead.error).toBeNull();
		expect(outsiderScheduleRead.data).toEqual([]);
		expect(anonymousStopRead.error).not.toBeNull();
	});

	it("accepts same-day exact boundaries, allows date-only boundaries, and atomically rejects reverse instants", async () => {
		const ready = fixture.ready();
		const context = await createParticipationContext(ready);

		const exact = await ready.viewer.client.rpc("set_my_stop_attendance", {
			p_stop_id: context.stopId,
			p_status: "attending",
			p_join_local_date: "2026-06-04",
			p_join_local_time: "18:00:00",
			p_leave_local_date: "2026-06-04",
			p_leave_local_time: "19:00:00",
			p_timezone: GLOBAL_TRIP_TEST_DATA.locations.zurich.timezone,
		});
		expect(exact.error).toBeNull();
		expect(exact.data).toMatchObject({
			stop_id: context.stopId,
			user_id: ready.viewer.id,
			join_local_date: "2026-06-04",
			join_local_time: "18:00:00",
			leave_local_date: "2026-06-04",
			leave_local_time: "19:00:00",
			timezone: GLOBAL_TRIP_TEST_DATA.locations.zurich.timezone,
		});

		const reverse = await ready.viewer.client.rpc("set_my_stop_attendance", {
			p_stop_id: context.stopId,
			p_status: "declined",
			p_join_local_date: "2026-06-04",
			p_join_local_time: "19:00:00",
			p_leave_local_date: "2026-06-04",
			p_leave_local_time: "18:00:00",
			p_timezone: GLOBAL_TRIP_TEST_DATA.locations.zurich.timezone,
		});
		expect(reverse.error?.message).toContain(
			"stop_attendance_leave_before_join",
		);

		const afterRejectedWrite = await ready.admin
			.from("stop_attendance")
			.select(
				"status,join_local_date,join_local_time,leave_local_date,leave_local_time,timezone",
			)
			.eq("stop_id", context.stopId)
			.eq("user_id", ready.viewer.id)
			.single();
		expect(afterRejectedWrite.error).toBeNull();
		expect(afterRejectedWrite.data).toEqual({
			status: "attending",
			join_local_date: "2026-06-04",
			join_local_time: "18:00:00",
			leave_local_date: "2026-06-04",
			leave_local_time: "19:00:00",
			timezone: GLOBAL_TRIP_TEST_DATA.locations.zurich.timezone,
		});

		const dateOnly = await ready.viewer.client.rpc("set_my_stop_attendance", {
			p_stop_id: context.stopId,
			p_status: "planned",
			p_join_local_date: "2026-06-04",
			p_join_local_time: null,
			p_leave_local_date: "2026-06-04",
			p_leave_local_time: null,
			p_timezone: GLOBAL_TRIP_TEST_DATA.locations.zurich.timezone,
		});
		expect(dateOnly.error).toBeNull();
		expect(dateOnly.data).toMatchObject({
			status: "planned",
			join_local_date: "2026-06-04",
			join_local_time: null,
			leave_local_date: "2026-06-04",
			leave_local_time: null,
		});
	});

	it("keeps attendance self-only even for an owner or editor", async () => {
		const ready = fixture.ready();
		const context = await createParticipationContext(ready);
		expectSuccess(
			await setStopAttendance(
				ready.viewer.client,
				context.stopId,
				"attending",
				"18:00:00",
			),
		);
		expectSuccess(
			await setScheduleAttendance(
				ready.viewer.client,
				context.scheduleId,
				"attending",
			),
		);

		const [ownerForgery, editorForgery, outsiderStop, outsiderSchedule] =
			await Promise.all([
				ready.owner.client
					.from("stop_attendance")
					.update({ status: "declined" })
					.eq("stop_id", context.stopId)
					.eq("user_id", ready.viewer.id)
					.select("user_id"),
				ready.editor.client
					.from("schedule_attendance")
					.update({ status: "declined" })
					.eq("schedule_id", context.scheduleId)
					.eq("user_id", ready.viewer.id)
					.select("user_id"),
				setStopAttendance(
					ready.outsider.client,
					context.stopId,
					"attending",
					"18:00:00",
				),
				setScheduleAttendance(
					ready.outsider.client,
					context.scheduleId,
					"attending",
				),
			]);
		expect(ownerForgery.error).toBeNull();
		expect(ownerForgery.data).toEqual([]);
		expect(editorForgery.error).toBeNull();
		expect(editorForgery.data).toEqual([]);
		expect(outsiderStop.error).not.toBeNull();
		expect(outsiderSchedule.error).not.toBeNull();

		const unchanged = await ready.admin
			.from("stop_attendance")
			.select("user_id,status")
			.eq("stop_id", context.stopId)
			.eq("user_id", ready.viewer.id)
			.single();
		expect(unchanged.error).toBeNull();
		expect(unchanged.data).toEqual({
			user_id: ready.viewer.id,
			status: "attending",
		});
	});

	it("preserves historical expense participants across attendance changes and membership revocation", async () => {
		const ready = fixture.ready();
		const context = await createParticipationContext(ready);
		const expense = await ready.owner.client.rpc(
			"create_expense_with_participants",
			{
				p_trip_id: ready.trip.id,
				p_schedule_id: context.scheduleId,
				p_title: `participation-regression-${ready.runId}`,
				p_total_amount: 100,
				p_currency: "KRW",
				p_fx_rate: 1,
				p_paid_by: ready.owner.id,
				p_expense_date: "2026-06-04",
				p_memo: "{}",
				p_usage_type: "shared",
				p_participants: [
					{ user_id: ready.owner.id, amount: 40, is_settled: false },
					{ user_id: ready.viewer.id, amount: 60, is_settled: false },
				],
			},
		);
		expectSuccess(expense);
		const expenseId = requireUuid(expense.data, "expense");
		const readMoney = () =>
			ready.admin
				.from("expense_participants")
				.select("user_id,amount,is_settled")
				.eq("expense_id", expenseId)
				.order("user_id");
		const beforeAttendance = await readMoney();
		expect(beforeAttendance.error).toBeNull();

		expectSuccess(
			await setStopAttendance(
				ready.viewer.client,
				context.stopId,
				"attending",
				"18:00:00",
			),
		);
		expectSuccess(
			await setScheduleAttendance(
				ready.viewer.client,
				context.scheduleId,
				"declined",
			),
		);
		const afterAttendance = await readMoney();
		expect(afterAttendance.error).toBeNull();
		expect(afterAttendance.data).toEqual(beforeAttendance.data);

		const originalMembership = await ready.admin
			.from("trip_members")
			.select("role,status,joined_at")
			.eq("trip_id", ready.trip.id)
			.eq("user_id", ready.viewer.id)
			.single();
		expect(originalMembership.error).toBeNull();
		try {
			const revoke = await ready.owner.client
				.from("trip_members")
				.delete()
				.eq("trip_id", ready.trip.id)
				.eq("user_id", ready.viewer.id)
				.select("user_id");
			expect(revoke.error).toBeNull();
			expect(revoke.data).toEqual([{ user_id: ready.viewer.id }]);

			const [
				afterRevocation,
				preservedAttendance,
				revokedRead,
				revokedWrite,
				revokedScheduleRead,
				revokedScheduleWrite,
			] = await Promise.all([
				readMoney(),
				ready.admin
					.from("stop_attendance")
					.select("user_id,status,join_local_time")
					.eq("stop_id", context.stopId)
					.eq("user_id", ready.viewer.id)
					.single(),
				ready.viewer.client
					.from("stop_attendance")
					.select("user_id")
					.eq("stop_id", context.stopId),
				setStopAttendance(
					ready.viewer.client,
					context.stopId,
					"declined",
				),
				ready.viewer.client
					.from("schedule_attendance")
					.select("user_id")
					.eq("schedule_id", context.scheduleId),
				setScheduleAttendance(
					ready.viewer.client,
					context.scheduleId,
					"attending",
				),
			]);
			expect(afterRevocation.error).toBeNull();
			expect(afterRevocation.data).toEqual(beforeAttendance.data);
			expect(preservedAttendance.error).toBeNull();
			expect(preservedAttendance.data).toEqual({
				user_id: ready.viewer.id,
				status: "attending",
				join_local_time: "18:00:00",
			});
			expect(revokedRead.error).toBeNull();
			expect(revokedRead.data).toEqual([]);
			expect(revokedWrite.error).not.toBeNull();
			expect(revokedScheduleRead.error).toBeNull();
			expect(revokedScheduleRead.data).toEqual([]);
			expect(revokedScheduleWrite.error).not.toBeNull();
		} finally {
			if (originalMembership.data !== null) {
				const restore = await ready.admin.from("trip_members").insert({
					trip_id: ready.trip.id,
					user_id: ready.viewer.id,
					role: originalMembership.data.role,
					status: originalMembership.data.status,
					joined_at: originalMembership.data.joined_at,
				});
				expect(restore.error).toBeNull();
			}
		}
	});

	it.each([["stop"], ["schedule"]] as const)(
		"serializes accepted-status revocation against %s attendance",
		async (kind) => {
			const ready = fixture.ready();
			const context = await createParticipationContext(ready);
			const originalMembership = await ready.admin
				.from("trip_members")
				.select("role,status,joined_at")
				.eq("trip_id", ready.trip.id)
				.eq("user_id", ready.viewer.id)
				.single();
			expectSuccess(originalMembership);
			const functionName =
				kind === "stop"
					? "set_my_stop_attendance"
					: "set_my_schedule_attendance";
			const observer = await EventDrivenLockObserver.open([
				kind === "stop"
					? "public.set_my_stop_attendance(uuid,text,date,time,date,time,text)"
					: "public.set_my_schedule_attendance(uuid,text)",
			]);
			try {
				const revocation = await LocalSqlSession.open();
				const revocationSignal = `PARTICIPATION_STATUS_REVOKED_${crypto.randomUUID()}`;
				try {
					await revocation.send(`
						begin;
						set local role authenticated;
						select set_config('request.jwt.claim.sub', '${ready.owner.id}', true);
						select set_config('request.jwt.claim.role', 'authenticated', true);
						update public.trip_members set status = 'pending'
						where trip_id = '${ready.trip.id}' and user_id = '${ready.viewer.id}';
						select '${revocationSignal}';
					`);
					await revocation.waitFor(new RegExp(`^${revocationSignal}$`, "m"));
					const lockWaits = observer.waitForFunctionLockWaits({
						functionName,
						minimumDistinctPids: 1,
					});
					const attendancePromise =
						kind === "stop"
							? setStopAttendance(
									ready.viewer.client,
									context.stopId,
									"attending",
									"18:00:00",
								)
							: setScheduleAttendance(
									ready.viewer.client,
									context.scheduleId,
									"attending",
								);
					const blocked = await lockWaits;
					await revocation.close(true);
					const attendance = await attendancePromise;
					expect(new Set(blocked.map(({ backendPid }) => backendPid)).size).toBe(1);
				expect(attendance.error?.message).toContain(
					kind === "stop"
						? "stop_attendance_write_forbidden"
						: "schedule_attendance_write_forbidden",
				);

				const persisted = await ready.admin
					.from(kind === "stop" ? "stop_attendance" : "schedule_attendance")
					.select(kind === "stop" ? "stop_id" : "schedule_id", {
						count: "exact",
						head: true,
					})
					.eq(
						kind === "stop" ? "stop_id" : "schedule_id",
						kind === "stop" ? context.stopId : context.scheduleId,
					)
					.eq("user_id", ready.viewer.id);
				expectSuccess(persisted);
				expect(persisted.count).toBe(0);
				} finally {
					try {
						await revocation.close();
					} finally {
						if (originalMembership.data !== null) {
							const restore = await ready.admin
								.from("trip_members")
								.update({
									status: originalMembership.data.status,
									joined_at: originalMembership.data.joined_at,
								})
								.eq("trip_id", ready.trip.id)
								.eq("user_id", ready.viewer.id);
							expect(restore.error).toBeNull();
						}
					}
				}
			} finally {
				await observer.close();
			}
		},
		30_000,
	);

	it("serializes membership deletion against v2 expense creation without partial money rows", async () => {
		const ready = fixture.ready();
		const historical = await ready.owner.client.rpc("create_expense_v2", {
			p_trip_id: ready.trip.id,
			p_schedule_id: null,
			p_place_id: null,
			p_title: `participation-historical-${ready.runId}`,
			p_original_amount_minor: 10_000,
			p_original_currency: "KRW",
			p_base_amount_minor: 10_000,
			p_fx_to_base: 1,
			p_fx_kind: "same_currency",
			p_provider: null,
			p_quoted_at: null,
			p_rate_date: null,
			p_fetched_at: null,
			p_paid_by: ready.owner.id,
			p_expense_date: "2026-06-04",
			p_memo: "{}",
			p_usage_type: "shared",
			p_participant_ids: [ready.owner.id, ready.viewer.id],
			p_participant_amounts_minor: [4_000, 6_000],
			p_idempotency_key: crypto.randomUUID(),
		});
		expectSuccess(historical);
		const historicalExpenseId = requireUuid(historical.data, "historical_expense");
		const historicalSplits = await ready.admin
			.from("expense_participants")
			.select("id,user_id,amount,is_settled")
			.eq("expense_id", historicalExpenseId)
			.order("user_id");
		expectSuccess(historicalSplits);
		expect(historicalSplits.data).toHaveLength(2);
		const historicalSplitIds = historicalSplits.data?.map(({ id }) => id) ?? [];
		const historicalMinors = await ready.admin
			.from("expense_participant_minor")
			.select("expense_participant_id,amount_minor")
			.in("expense_participant_id", historicalSplitIds)
			.order("expense_participant_id");
		expectSuccess(historicalMinors);

		const originalMembership = await ready.admin
			.from("trip_members")
			.select("role,status,joined_at")
			.eq("trip_id", ready.trip.id)
			.eq("user_id", ready.viewer.id)
			.single();
		expectSuccess(originalMembership);
		const racingTitle = `participation-race-${crypto.randomUUID()}`;
		const observer = await EventDrivenLockObserver.open([
			"public.create_expense_v2(uuid,uuid,uuid,text,bigint,text,bigint,numeric,text,text,timestamptz,date,timestamptz,uuid,date,text,text,uuid[],bigint[],text)",
		]);
		try {
			const leave = await LocalSqlSession.open();
			const leaveSignal = `PARTICIPATION_LEAVE_OPEN_${crypto.randomUUID()}`;
			try {
				await leave.send(`
					begin;
					set local role authenticated;
					select set_config('request.jwt.claim.sub', '${ready.viewer.id}', true);
					select set_config('request.jwt.claim.role', 'authenticated', true);
					delete from public.trip_members
					where trip_id = '${ready.trip.id}' and user_id = '${ready.viewer.id}';
					select '${leaveSignal}';
				`);
				await leave.waitFor(new RegExp(`^${leaveSignal}$`, "m"));
				const lockWaits = observer.waitForFunctionLockWaits({
					functionName: "create_expense_v2",
					minimumDistinctPids: 1,
				});
				const creationPromise = Promise.resolve(
					ready.owner.client.rpc("create_expense_v2", {
						p_trip_id: ready.trip.id,
						p_schedule_id: null,
						p_place_id: null,
						p_title: racingTitle,
						p_original_amount_minor: 10_000,
						p_original_currency: "KRW",
						p_base_amount_minor: 10_000,
						p_fx_to_base: 1,
						p_fx_kind: "same_currency",
						p_provider: null,
						p_quoted_at: null,
						p_rate_date: null,
						p_fetched_at: null,
						p_paid_by: ready.owner.id,
						p_expense_date: "2026-06-04",
						p_memo: "{}",
						p_usage_type: "shared",
						p_participant_ids: [ready.owner.id, ready.viewer.id],
						p_participant_amounts_minor: [4_000, 6_000],
						p_idempotency_key: crypto.randomUUID(),
					}),
				);
				const blocked = await lockWaits;
				expect(new Set(blocked.map(({ backendPid }) => backendPid)).size).toBe(1);
				await leave.close(true);
				const creation = await creationPromise;
			expect(creation.error?.message).toContain(
				"expense_participant_not_accepted_member",
			);

			const [newExpenses, preservedSplits, preservedMinors] = await Promise.all([
				ready.admin
					.from("expenses")
					.select("id", { count: "exact", head: true })
					.eq("trip_id", ready.trip.id)
					.eq("title", racingTitle),
				ready.admin
					.from("expense_participants")
					.select("id,user_id,amount,is_settled")
					.eq("expense_id", historicalExpenseId)
					.order("user_id"),
				ready.admin
					.from("expense_participant_minor")
					.select("expense_participant_id,amount_minor")
					.in("expense_participant_id", historicalSplitIds)
					.order("expense_participant_id"),
			]);
			expectSuccess(newExpenses);
			expect(newExpenses.count).toBe(0);
			expectSuccess(preservedSplits);
			expect(preservedSplits.data).toEqual(historicalSplits.data);
			expectSuccess(preservedMinors);
			expect(preservedMinors.data).toEqual(historicalMinors.data);
			} finally {
				try {
					await leave.close();
				} finally {
					if (originalMembership.data !== null) {
						const restore = await ready.admin.from("trip_members").upsert(
							{
								trip_id: ready.trip.id,
								user_id: ready.viewer.id,
								role: originalMembership.data.role,
								status: originalMembership.data.status,
								joined_at: originalMembership.data.joined_at,
							},
							{ onConflict: "trip_id,user_id" },
						);
						expect(restore.error).toBeNull();
					}
				}
			}
		} finally {
			await observer.close();
		}
	}, 30_000);
});
