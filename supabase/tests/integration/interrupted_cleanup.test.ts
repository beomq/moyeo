import { afterAll, describe, expect, it } from "bun:test";
import { createClient } from "../../../apps/web/node_modules/@supabase/supabase-js/dist/index.mjs";
import { runLocalSql } from "./local_database_support";
import { readLocalSupabaseStatus } from "./local_supabase_status";
import {
	createRunMarker,
	markerFilePath,
	readRunMarkerLedger,
	registerRunResource,
	sweepInterruptedRuns,
} from "./privacy_cleanup_support";
import { clientOptions, createSyntheticUser } from "./privacy_test_support";

describe("expense privacy interrupted-run cleanup", () => {
	afterAll(async () => {
		const status = readLocalSupabaseStatus();
		const admin = createClient(
			status.apiUrl.href,
			status.serviceRoleKey,
			clientOptions,
		);
		await sweepInterruptedRuns(admin);
	});

	it("persists the exact abrupt ledger and removes every prior-process resource", async () => {
		// Given
		const status = readLocalSupabaseStatus();
		const admin = createClient(
			status.apiUrl.href,
			status.serviceRoleKey,
			clientOptions,
		);
		await sweepInterruptedRuns(admin);
		const marker = await createRunMarker(999_999);
		const userId = crypto.randomUUID();
		await registerRunResource(marker, { kind: "user", id: userId });
		const user = await createSyntheticUser(admin, marker.label, userId);
		const tripId = crypto.randomUUID();
		const unrelatedTripId = crypto.randomUUID();
		await registerRunResource(marker, { kind: "trip", id: tripId });
		await registerRunResource(marker, { kind: "trip", id: unrelatedTripId });
		const tripWrite = await admin.from("trips").insert({
			id: tripId,
			title: marker.label,
			start_date: "2026-01-01",
			end_date: "2026-01-02",
			base_currency: "KRW",
			created_by: user.id,
		});
		expect(tripWrite.error).toBeNull();
		const unrelatedTripWrite = await admin.from("trips").insert({
			id: unrelatedTripId,
			title: crypto.randomUUID(),
			start_date: "2026-01-01",
			end_date: "2026-01-02",
			base_currency: "KRW",
			created_by: user.id,
		});
		expect(unrelatedTripWrite.error).toBeNull();
		const objectPath = `trips/${tripId}/photos/${crypto.randomUUID()}.bin`;
		const unrelatedObjectPath = `trips/${unrelatedTripId}/photos/${crypto.randomUUID()}.bin`;
		await registerRunResource(marker, { kind: "object", path: objectPath });
		await registerRunResource(marker, {
			kind: "object",
			path: unrelatedObjectPath,
		});
		const objectWrite = await admin.storage
			.from("trip-assets")
			.upload(objectPath, new Blob(["probe"]));
		expect(objectWrite.error).toBeNull();
		const unrelatedObjectWrite = await admin.storage
			.from("trip-assets")
			.upload(unrelatedObjectPath, new Blob(["probe"]));
		expect(unrelatedObjectWrite.error).toBeNull();
		const jobWrite = runLocalSql(`
      insert into private.trip_deletion_jobs (
        trip_id, requested_by, idempotency_key
      ) values ('${tripId}', '${userId}', '${crypto.randomUUID()}');
      insert into private.account_erasure_jobs (subject_id) values ('${userId}');
    `);
		expect(jobWrite.succeeded).toBeTrue();
		expect(await readRunMarkerLedger(marker)).toEqual({
			schemaVersion: 1,
			userIds: [userId],
			tripIds: [tripId, unrelatedTripId],
			objectPaths: [objectPath, unrelatedObjectPath],
		});
		const beforeSweep = await admin
			.from("trips")
			.select("id")
			.in("id", [tripId, unrelatedTripId]);
		expect(beforeSweep.data).toHaveLength(2);

		// When
		const swept = await sweepInterruptedRuns(admin);

		// Then
		expect(swept).toBeGreaterThanOrEqual(1);
		expect(await Bun.file(markerFilePath(marker)).exists()).toBeFalse();
		const trips = await admin
			.from("trips")
			.select("id")
			.in("id", [tripId, unrelatedTripId]);
		expect(trips.error).toBeNull();
		expect(trips.data).toHaveLength(0);
		const objectRead = await admin.storage
			.from("trip-assets")
			.download(objectPath);
		expect(objectRead.error).not.toBeNull();
		const unrelatedObjectRead = await admin.storage
			.from("trip-assets")
			.download(unrelatedObjectPath);
		expect(unrelatedObjectRead.error).not.toBeNull();
		const users = await admin.auth.admin.listUsers({ page: 1, perPage: 1000 });
		expect(users.error).toBeNull();
		expect(
			users.data.users.filter((candidate) =>
				candidate.email?.startsWith(marker.label),
			).length,
		).toBe(0);
		const privateRows = runLocalSql(`
        select
          (select count(*) from private.trip_deletion_jobs
            where trip_id = '${tripId}' or requested_by = '${userId}'),
          (select count(*) from private.account_erasure_jobs
            where subject_id = '${userId}');
      `);
		expect(privateRows.succeeded).toBeTrue();
		expect(privateRows.output).toBe("0|0");
	}, 60_000);
});
