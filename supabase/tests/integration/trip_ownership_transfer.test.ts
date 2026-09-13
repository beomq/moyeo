import { afterEach, beforeEach, describe, expect, it } from "bun:test";
import {
  GlobalTripFixture,
  LocalSqlSession,
  readLocalSupabaseStatus,
  runLocalSql,
} from "./global_trip_test_support";

function startAuthenticatedTransfer(
  actorId: string,
  tripId: string,
  targetId: string,
): Bun.Subprocess<"ignore", "ignore", "pipe"> {
  const databaseUrl = readLocalSupabaseStatus().databaseUrl;
  if (databaseUrl === null) throw new TypeError("local_database_url_missing");
  return Bun.spawn(
    [
      "psql",
      databaseUrl.href,
      "--no-psqlrc",
      "--quiet",
      "--set",
      "ON_ERROR_STOP=1",
      "--command",
      `begin;
			 set local role authenticated;
			 select set_config('request.jwt.claim.sub', '${actorId}', true);
			 select public.transfer_trip_ownership('${tripId}', '${targetId}');
			 commit;`,
    ],
    { stdin: "ignore", stdout: "ignore", stderr: "pipe" },
  );
}

async function waitForBlockedRpcCount(
  tripId: string,
  expected: number,
): Promise<number> {
  const deadline = Date.now() + 10_000;
  while (Date.now() < deadline) {
    const result = runLocalSql(`
			select count(*)
			from pg_catalog.pg_stat_activity activity
			where activity.state = 'active'
			  and activity.wait_event_type = 'Lock'
			  and activity.query like '%transfer_trip_ownership(''${tripId}''%';
		`);
    const count = Number(result.output);
    if (result.succeeded && count >= expected) return count;
    await new Promise<void>((resolve) => setImmediate(resolve));
  }
  return 0;
}

describe("authenticated trip ownership transfer", () => {
  let fixture: GlobalTripFixture;

  beforeEach(async () => {
    fixture = new GlobalTripFixture();
    await fixture.initialize();
  }, 60_000);

  afterEach(async () => {
    expect(await fixture.cleanup()).toBe(0);
  }, 60_000);

  it("allows only the accepted owner to transfer to an accepted member", async () => {
    const ready = fixture.ready();
    const [editorAttempt, viewerAttempt, outsiderAttempt, anonymousAttempt] =
      await Promise.all([
        ready.editor.client.rpc("transfer_trip_ownership", {
          p_trip_id: ready.trip.id,
          p_new_owner_id: ready.viewer.id,
        }),
        ready.viewer.client.rpc("transfer_trip_ownership", {
          p_trip_id: ready.trip.id,
          p_new_owner_id: ready.editor.id,
        }),
        ready.outsider.client.rpc("transfer_trip_ownership", {
          p_trip_id: ready.trip.id,
          p_new_owner_id: ready.editor.id,
        }),
        ready.anonymous.rpc("transfer_trip_ownership", {
          p_trip_id: ready.trip.id,
          p_new_owner_id: ready.editor.id,
        }),
      ]);
    expect(editorAttempt.error?.message).toContain("trip_owner_required");
    expect(viewerAttempt.error?.message).toContain("trip_owner_required");
    expect(outsiderAttempt.error?.message).toContain("trip_owner_required");
    expect(anonymousAttempt.error).not.toBeNull();

    const makePending = await ready.admin
      .from("trip_members")
      .update({ status: "pending" })
      .eq("trip_id", ready.trip.id)
      .eq("user_id", ready.viewer.id);
    expect(makePending.error).toBeNull();
    const pendingTarget = await ready.owner.client.rpc(
      "transfer_trip_ownership",
      {
        p_trip_id: ready.trip.id,
        p_new_owner_id: ready.viewer.id,
      },
    );
    expect(pendingTarget.error?.message).toContain(
      "trip_owner_transfer_target_not_accepted",
    );
    const restoreAccepted = await ready.admin
      .from("trip_members")
      .update({ status: "accepted" })
      .eq("trip_id", ready.trip.id)
      .eq("user_id", ready.viewer.id);
    expect(restoreAccepted.error).toBeNull();

    const transfer = await ready.owner.client.rpc("transfer_trip_ownership", {
      p_trip_id: ready.trip.id,
      p_new_owner_id: ready.viewer.id,
    });
    expect(transfer.error).toBeNull();
    expect(transfer.data).toBe(ready.viewer.id);

    const rows = await ready.admin
      .from("trip_members")
      .select("user_id,role,status")
      .eq("trip_id", ready.trip.id)
      .order("user_id");
    expect(rows.error).toBeNull();
    expect(rows.data?.filter((row) => row.role === "owner")).toEqual([
      { user_id: ready.viewer.id, role: "owner", status: "accepted" },
    ]);
    expect(rows.data?.find((row) => row.user_id === ready.owner.id)?.role).toBe(
      "editor",
    );
  });

  it("serializes concurrent handovers and commits exactly one owner", async () => {
    const ready = fixture.ready();
    const blocker = await LocalSqlSession.open();
    try {
      await blocker.send(
        `begin; select 1 from public.trips where id = '${ready.trip.id}' for update; select 'PID:' || pg_backend_pid(); \\echo OWNER_LOCKED`,
      );
      const locked = await blocker.waitFor(/^OWNER_LOCKED$/m);
      const blockerPid = Number(locked.output.match(/PID:(\d+)/)?.[1]);
      expect(Number.isInteger(blockerPid)).toBeTrue();

      const transfers = [ready.editor.id, ready.viewer.id].map((targetId) =>
        startAuthenticatedTransfer(ready.owner.id, ready.trip.id, targetId),
      );
      const blockedCount = await waitForBlockedRpcCount(ready.trip.id, 2);
      await blocker.close(true);

      const exitCodes = await Promise.all(
        transfers.map((process) => process.exited),
      );
      expect(exitCodes.filter((code) => code === 0)).toHaveLength(1);
      expect(exitCodes.filter((code) => code !== 0)).toHaveLength(1);
      const failures = await Promise.all(
        transfers.map((process) => new Response(process.stderr).text()),
      );
      expect(blockedCount, failures.join("\n")).toBe(2);
      expect(failures.join("\n")).toContain("trip_owner_required");
    } finally {
      await blocker.close();
    }

    const owners = await ready.admin
      .from("trip_members")
      .select("user_id")
      .eq("trip_id", ready.trip.id)
      .eq("status", "accepted")
      .eq("role", "owner");
    expect(owners.error).toBeNull();
    expect(owners.data).toHaveLength(1);
  }, 20_000);

  it("rejects direct RLS attempts to create, remove, or replace the owner", async () => {
    const ready = fixture.ready();
    const directPromote = await ready.owner.client
      .from("trip_members")
      .update({ role: "owner" })
      .eq("trip_id", ready.trip.id)
      .eq("user_id", ready.editor.id);
    expect(directPromote.error).not.toBeNull();

    const directDemote = await ready.owner.client
      .from("trip_members")
      .update({ role: "editor" })
      .eq("trip_id", ready.trip.id)
      .eq("user_id", ready.owner.id)
      .select("user_id");
    expect(directDemote.error).toBeNull();
    expect(directDemote.data).toEqual([]);

    const directLeave = await ready.owner.client
      .from("trip_members")
      .delete()
      .eq("trip_id", ready.trip.id)
      .eq("user_id", ready.owner.id);
    expect(directLeave.error).not.toBeNull();

    const owners = await ready.admin
      .from("trip_members")
      .select("user_id")
      .eq("trip_id", ready.trip.id)
      .eq("status", "accepted")
      .eq("role", "owner");
    expect(owners.data).toEqual([{ user_id: ready.owner.id }]);
  });

  it("moves real control and delete authority without rewriting creator attribution", async () => {
    const ready = fixture.ready();
    const transfer = await ready.owner.client.rpc("transfer_trip_ownership", {
      p_trip_id: ready.trip.id,
      p_new_owner_id: ready.viewer.id,
    });
    expect(transfer.error).toBeNull();

    const staleOwnerUpdate = await ready.owner.client
      .from("trips")
      .update({ title: `${ready.runId}-stale-owner` })
      .eq("id", ready.trip.id)
      .select("id");
    expect(staleOwnerUpdate.error).toBeNull();
    expect(staleOwnerUpdate.data).toEqual([]);

    const attributionRewrite = await ready.viewer.client
      .from("trips")
      .update({ created_by: ready.viewer.id })
      .eq("id", ready.trip.id);
    expect(attributionRewrite.error?.message).toContain(
      "trip_creator_attribution_immutable",
    );

    const newOwnerUpdate = await ready.viewer.client
      .from("trips")
      .update({ title: `${ready.runId}-new-owner` })
      .eq("id", ready.trip.id)
      .select("id,created_by")
      .single();
    expect(newOwnerUpdate.error).toBeNull();
    expect(newOwnerUpdate.data).toEqual({
      id: ready.trip.id,
      created_by: ready.owner.id,
    });

    const staleDeleteClaim = await ready.owner.client.rpc(
      "claim_trip_deletion",
      {
        p_trip_id: ready.trip.id,
        p_idempotency_key: `${ready.runId}-stale-delete`,
      },
    );
    expect(staleDeleteClaim.error?.message).toContain(
      "trip_deletion_owner_required",
    );

    const newOwnerDeleteClaim = await ready.viewer.client.rpc(
      "claim_trip_deletion",
      {
        p_trip_id: ready.trip.id,
        p_idempotency_key: `${ready.runId}-new-delete`,
      },
    );
    expect(newOwnerDeleteClaim.error).toBeNull();
    expect(newOwnerDeleteClaim.data?.[0]).toMatchObject({
      status: "running",
      claimed: true,
    });

    const memberships = await ready.admin
      .from("trip_members")
      .select("user_id,status")
      .eq("trip_id", ready.trip.id);
    expect(memberships.error).toBeNull();
    expect(memberships.data).toHaveLength(3);
  });
});
