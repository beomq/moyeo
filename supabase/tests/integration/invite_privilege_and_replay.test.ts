import { afterEach, beforeEach, describe, expect, it } from "bun:test";
import { PrivacyFixture } from "./expense_privacy_fixture";
import {
	acceptedMemberSchema,
	emailFor,
	inviteMetadataSchema,
	inviteUseSchema,
	issueInvite,
	syntheticInviteToken,
	uuidSchema,
} from "./invite_test_support";

let fixture: PrivacyFixture | undefined;

describe("Task 5 invite privilege and replay contract", () => {
	beforeEach(async () => {
		fixture = new PrivacyFixture();
		await fixture.initialize();
	}, 60_000);

	afterEach(async () => {
		expect(await currentFixture().cleanup()).toBe(0);
		fixture = undefined;
	}, 60_000);

	it("issues only permitted roles and derives creator data server-side", async () => {
		const ready = currentFixture().ready();
		const targetEmail = await emailFor(ready, ready.pendingId);
		const ownerToken = await issueInvite(ready.b, {
			tripId: ready.tripId,
			role: "editor",
			email: ` ${targetEmail.toUpperCase()} `,
			expiresAt: new Date(Date.now() + 3_600_000).toISOString(),
			maxUses: 1,
		});
		const editorToken = await issueInvite(ready.a, {
			tripId: ready.tripId,
			role: "viewer",
		});
		const ownerMetadata = await ready.admin
			.from("trip_invites")
			.select("created_by,email,max_uses,role")
			.eq("token", ownerToken)
			.single();
		const editorMetadata = await ready.admin
			.from("trip_invites")
			.select("created_by,email,max_uses,role")
			.eq("token", editorToken)
			.single();

		expect(ownerMetadata.error).toBeNull();
		expect(editorMetadata.error).toBeNull();
		expect(inviteMetadataSchema.parse(ownerMetadata.data)).toEqual({
			created_by: ready.bId,
			email: targetEmail.toLowerCase(),
			max_uses: 1,
			role: "editor",
		});
		expect(inviteMetadataSchema.parse(editorMetadata.data)).toEqual({
			created_by: ready.aId,
			email: null,
			max_uses: 10,
			role: "viewer",
		});

		const ownerRoleAttempts = await Promise.all(
			[ready.b, ready.a, ready.c, ready.pending, ready.nonmember, ready.anonymous].map(
				(client) =>
					client.rpc("create_trip_invite", {
						p_trip_id: ready.tripId,
						p_role: "owner",
					}),
			),
		);
		for (const attempt of ownerRoleAttempts) {
			expect(attempt.error).not.toBeNull();
			expect(attempt.data).toBeNull();
		}

		const prohibitedIssuers = await Promise.all(
			[ready.c, ready.pending, ready.nonmember, ready.anonymous].map((client) =>
				client.rpc("create_trip_invite", {
					p_trip_id: ready.tripId,
					p_role: "viewer",
				}),
			),
		);
		for (const attempt of prohibitedIssuers) {
			expect(attempt.error).not.toBeNull();
			expect(attempt.data).toBeNull();
		}
	});

	it("rejects direct invite metadata and mutations plus malformed issuance input", async () => {
		const ready = currentFixture().ready();
		const directAttempts = await Promise.all([
			ready.b.from("trip_invites").select("id,email,token").eq("trip_id", ready.tripId),
			ready.a.from("trip_invites").update({ is_active: false }).eq("trip_id", ready.tripId),
			ready.c.from("trip_invites").delete().eq("trip_id", ready.tripId),
			ready.anonymous.from("trip_invites").insert({
				trip_id: ready.tripId,
				token: syntheticInviteToken(),
				role: "viewer",
				created_by: ready.bId,
			}),
		]);
		for (const attempt of directAttempts) {
			expect(attempt.error?.code).toBe("42501");
			expect(attempt.data).toBeNull();
		}

		const malformedAttempts = await Promise.all([
			ready.b.rpc("create_trip_invite", {
				p_trip_id: ready.tripId,
				p_role: "viewer",
				p_email: "not-an-email",
			}),
			ready.b.rpc("create_trip_invite", {
				p_trip_id: ready.tripId,
				p_role: "viewer",
				p_expires_at: new Date(Date.now() - 1_000).toISOString(),
			}),
			ready.b.rpc("create_trip_invite", {
				p_trip_id: ready.tripId,
				p_role: "viewer",
				p_max_uses: 11,
			}),
		]);
		for (const attempt of malformedAttempts) {
			expect(attempt.error).not.toBeNull();
			expect(attempt.data).toBeNull();
		}
	});

	it("binds acceptance to email role status and one bounded use", async () => {
		const ready = currentFixture().ready();
		const targetEmail = await emailFor(ready, ready.pendingId);
		const token = await issueInvite(ready.b, {
			tripId: ready.tripId,
			role: "editor",
			email: targetEmail,
			maxUses: 1,
		});
		const mismatch = await ready.nonmember.rpc("accept_trip_invite", { p_token: token });
		expect(mismatch.error).not.toBeNull();
		expect(mismatch.data).toBeNull();

		const first = await ready.pending.rpc("accept_trip_invite", { p_token: token });
		const replay = await ready.pending.rpc("accept_trip_invite", { p_token: token });
		expect(first.error).toBeNull();
		expect(replay.error).toBeNull();
		expect(uuidSchema.parse(first.data)).toBe(ready.tripId);
		expect(uuidSchema.parse(replay.data)).toBe(ready.tripId);

		const member = await ready.admin
			.from("trip_members")
			.select("role,status")
			.eq("trip_id", ready.tripId)
			.eq("user_id", ready.pendingId)
			.single();
		const invite = await ready.admin
			.from("trip_invites")
			.select("used_count")
			.eq("token", token)
			.single();
		expect(member.error).toBeNull();
		expect(invite.error).toBeNull();
		expect(acceptedMemberSchema.parse(member.data)).toEqual({
			role: "editor",
			status: "accepted",
		});
		expect(inviteUseSchema.parse(invite.data).used_count).toBe(1);
	});

	it("serializes different-user redemption without over-consuming capacity", async () => {
		const ready = currentFixture().ready();
		const removal = await ready.admin
			.from("trip_members")
			.delete()
			.eq("trip_id", ready.tripId)
			.eq("user_id", ready.cId);
		expect(removal.error).toBeNull();
		const token = await issueInvite(ready.b, {
			tripId: ready.tripId,
			role: "viewer",
			maxUses: 1,
		});
		const attempts = await Promise.all([
			ready.c.rpc("accept_trip_invite", { p_token: token }),
			ready.nonmember.rpc("accept_trip_invite", { p_token: token }),
		]);
		const acceptedAttempts = attempts.filter((attempt) => attempt.error === null);
		const rejectedAttempts = attempts.filter((attempt) => attempt.error !== null);
		expect(acceptedAttempts).toHaveLength(1);
		expect(rejectedAttempts).toHaveLength(1);
		expect(uuidSchema.safeParse(acceptedAttempts[0]?.data).success).toBeTrue();

		const invite = await ready.admin
			.from("trip_invites")
			.select("used_count")
			.eq("token", token)
			.single();
		const memberships = await ready.admin
			.from("trip_members")
			.select("role,status")
			.eq("trip_id", ready.tripId)
			.in("user_id", [ready.cId, ready.nonmemberId]);
		expect(invite.error).toBeNull();
		expect(memberships.error).toBeNull();
		expect(inviteUseSchema.parse(invite.data).used_count).toBe(1);
		expect(memberships.data).toHaveLength(1);
		expect(acceptedMemberSchema.parse(memberships.data?.[0])).toEqual({
			role: "viewer",
			status: "accepted",
		});
	});
});

function currentFixture(): PrivacyFixture {
	if (fixture === undefined) {
		throw new TypeError("task5_fixture_unavailable");
	}
	return fixture;
}
