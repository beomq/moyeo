import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { z } from "../../../apps/web/node_modules/zod/index.js";
import {
	PrivacyFixture,
	type ReadyPrivacyFixture,
} from "./expense_privacy_fixture";

const displayRowsSchema = z.array(
	z
		.object({
			id: z.string().uuid(),
			name: z.string().nullable(),
			avatar_url: z.string().nullable(),
		})
		.strict(),
);

const farFutureExpiresAt = "2099-01-01T00:00:00.000Z" as const;

const inviteMetadataSchema = z.object({
	id: z.string().uuid(),
	email: z.string().email(),
	expires_at: z.string(),
});

describe("Task 4 release authorization actor matrix", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("keeps accepted self profile and trip reads available", async () => {
		// Given
		const ready = fixture.ready();

		// When
		const [trip, profile] = await Promise.all([
			ready.a.from("trips").select("id").eq("id", ready.tripId),
			ready.a.from("profiles").select("id").eq("id", ready.aId),
		]);

		// Then
		expect(trip.error).toBeNull();
		expect(trip.data).toHaveLength(1);
		expect(profile.error).toBeNull();
		expect(profile.data).toHaveLength(1);
	});

	it("returns only accepted co-member display fields through PostgREST RPC", async () => {
		// Given
		const ready = fixture.ready();

		// When
		const [displays, directProfile] = await Promise.all([
			ready.a.rpc("list_trip_member_displays", { p_trip_id: ready.tripId }),
			ready.a
				.from("profiles")
				.select("id,email")
				.eq("id", ready.bId),
		]);

		// Then
		expect(displays.error).toBeNull();
		const parsedDisplays = displayRowsSchema.parse(displays.data);
		expect(parsedDisplays.map((display) => display.id).sort()).toEqual(
			[ready.aId, ready.bId, ready.cId].sort(),
		);
		for (const display of parsedDisplays) {
			expect(Object.keys(display).sort()).toEqual(["avatar_url", "id", "name"]);
		}
		expect(directProfile.error).toBeNull();
		expect(directProfile.data).toHaveLength(0);
	});

	it("returns empty or denied PostgREST display access for outsider invite-only pending and anonymous actors", async () => {
		// Given
		const ready = fixture.ready();
		const outsider = await ready.nonmember.rpc("list_trip_member_displays", {
			p_trip_id: ready.tripId,
		});
		expect(outsider.error).toBeNull();
		expect(displayRowsSchema.parse(outsider.data)).toEqual([]);
		await createEmailTargetedFarFutureInvite(ready, ready.nonmemberId);

		// When
		const inviteOnly = await ready.nonmember.rpc("list_trip_member_displays", {
			p_trip_id: ready.tripId,
		});
		const pendingMemberships = await ready.admin.from("trip_members").insert([
			{
				trip_id: ready.tripId,
				user_id: ready.nonmemberId,
				role: "viewer",
				status: "pending",
			},
			{
				trip_id: ready.tripId,
				user_id: ready.pendingId,
				role: "viewer",
				status: "pending",
			},
		]);
		expect(pendingMemberships.error).toBeNull();
		const [pendingSubject, pendingActor, anonymous] = await Promise.all([
			ready.nonmember.rpc("list_trip_member_displays", {
				p_trip_id: ready.tripId,
			}),
			ready.pending.rpc("list_trip_member_displays", {
				p_trip_id: ready.tripId,
			}),
			ready.anonymous.rpc("list_trip_member_displays", {
				p_trip_id: ready.tripId,
			}),
		]);

		// Then
		expect(inviteOnly.error).toBeNull();
		expect(displayRowsSchema.parse(inviteOnly.data)).toEqual([]);
		expect(pendingSubject.error).toBeNull();
		expect(displayRowsSchema.parse(pendingSubject.data)).toEqual([]);
		expect(pendingActor.error).toBeNull();
		expect(displayRowsSchema.parse(pendingActor.data)).toEqual([]);
		expect(anonymous.error).not.toBeNull();
		expect(anonymous.data).toBeNull();
	});

	it("denies direct invite reads and mutations while preserving sanctioned redemption", async () => {
		// Given
		const ready = fixture.ready();
		const invite = await createEmailTargetedFarFutureInvite(ready, ready.pendingId);

		// When
		const [memberRead, outsiderRead, anonymousRead, insert, update, remove] =
			await Promise.all([
				ready.a
					.from("trip_invites")
					.select("id,email,token")
					.eq("trip_id", ready.tripId),
				ready.nonmember
					.from("trip_invites")
					.select("id,email,token")
					.eq("trip_id", ready.tripId),
				ready.anonymous
					.from("trip_invites")
					.select("id,email,token")
					.eq("trip_id", ready.tripId),
				ready.b.from("trip_invites").insert({
					id: crypto.randomUUID(),
					trip_id: ready.tripId,
					token: crypto.randomUUID(),
					email: "task4-direct-mutation@example.invalid",
					role: "viewer",
					expires_at: farFutureExpiresAt,
					max_uses: 1,
					used_count: 0,
					is_active: true,
					created_by: ready.bId,
				}),
				ready.b
					.from("trip_invites")
					.update({ is_active: false })
					.eq("id", invite.id),
				ready.b.from("trip_invites").delete().eq("id", invite.id),
			]);

		// Then
		for (const result of [memberRead, outsiderRead, anonymousRead, insert, update, remove]) {
			expect(result.error?.code).toBe("42501");
			expect(result.data).toBeNull();
		}
		const redeemed = await ready.pending.rpc("accept_trip_invite", {
			p_token: invite.token,
		});
		expect(redeemed.error).toBeNull();
		expect(redeemed.data).toBe(ready.tripId);
		const acceptedTrip = await ready.pending
			.from("trips")
			.select("id")
			.eq("id", ready.tripId);
		expect(acceptedTrip.error).toBeNull();
		expect(acceptedTrip.data).toHaveLength(1);
	});
});

async function createEmailTargetedFarFutureInvite(
	ready: ReadyPrivacyFixture,
	inviteeId: string,
): Promise<{ readonly id: string; readonly token: string }> {
	const invitee = await ready.admin.auth.admin.getUserById(inviteeId);
	if (invitee.error !== null || invitee.data.user?.email === undefined) {
		throw new TypeError("task4_invitee_email_unavailable");
	}
	const token = crypto.randomUUID();
	const created = await ready.admin
		.from("trip_invites")
		.insert({
			id: crypto.randomUUID(),
			trip_id: ready.tripId,
			token,
			email: invitee.data.user.email,
			role: "viewer",
			expires_at: farFutureExpiresAt,
			max_uses: 1,
			used_count: 0,
			is_active: true,
			created_by: ready.bId,
		})
		.select("id,email,expires_at")
		.single();
	if (created.error !== null) {
		throw new TypeError("task4_invite_creation_failed");
	}
	const metadata = inviteMetadataSchema.parse(created.data);
	if (
		metadata.email !== invitee.data.user.email ||
		Date.parse(metadata.expires_at) !== Date.parse(farFutureExpiresAt)
	) {
		throw new TypeError("task4_invite_metadata_mismatch");
	}
	return { id: metadata.id, token };
}
