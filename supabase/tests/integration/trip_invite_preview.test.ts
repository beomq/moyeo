import { afterEach, beforeEach, describe, expect, it } from "bun:test";
import type { SupabaseClient } from "@supabase/supabase-js";
import {
	PrivacyFixture,
	type ReadyPrivacyFixture,
} from "./expense_privacy_fixture";
import { emailFor, syntheticInviteToken } from "./invite_test_support";

type InviteState = {
	readonly email?: string;
	readonly role?: "owner" | "editor" | "viewer";
	readonly expires_at?: string;
	readonly max_uses?: number;
	readonly used_count?: number;
	readonly is_active?: boolean;
};

const ended: InviteState = { expires_at: "2026-01-01T00:00:00.000Z" };
const usedUp: InviteState = { max_uses: 1, used_count: 1 };
const disabled: InviteState = { is_active: false };
const ownerRole: InviteState = { role: "owner" };

let fixture: PrivacyFixture | undefined;

describe("trip invite preview", () => {
	beforeEach(async () => {
		fixture = new PrivacyFixture();
		await fixture.initialize();
	}, 60_000);

	afterEach(async () => {
		expect(await currentFixture().cleanup()).toBe(0);
		fixture = undefined;
	}, 60_000);

	it("is callable only by signed-in users", async () => {
		const ready = currentFixture().ready();
		const token = await seedInvite(ready);

		for (const client of [ready.anonymous, ready.admin]) {
			const denied = await preview(client, token);
			expect(denied.error?.code).toBe("42501");
			expect(denied.data).toBeNull();
		}
	});

	it("shows a stranger only the name and days without opening the trip or using the invite", async () => {
		const ready = currentFixture().ready();
		const card = await tripCard(ready);
		const token = await seedInvite(ready, {
			email: ` ${(await emailFor(ready, ready.nonmemberId)).toUpperCase()} `,
			max_uses: 1,
		});
		const before = await storedState(ready, token);

		for (let call = 0; call < 10; call += 1) {
			const shown = await preview(ready.nonmember, token);
			expect(shown.error).toBeNull();
			expect(shown.data).toEqual({ ...card, is_member: false });
		}

		expect(await storedState(ready, token)).toEqual(before);
		const [trips, members] = await Promise.all([
			ready.nonmember.from("trips").select("id").eq("id", ready.tripId),
			ready.nonmember
				.from("trip_members")
				.select("user_id")
				.eq("trip_id", ready.tripId),
		]);
		expect(trips.error).toBeNull();
		expect(trips.data).toEqual([]);
		expect(members.error).toBeNull();
		expect(members.data).toEqual([]);

		const joined = await ready.nonmember.rpc("accept_trip_invite", {
			p_token: token,
		});
		expect(joined.error).toBeNull();
		expect(joined.data).toBe(ready.tripId);
	});

	it("refuses a stranger exactly as redemption does and leaks no trip data", async () => {
		const ready = currentFixture().ready();
		const otherEmail = await emailFor(ready, ready.pendingId);
		const refusals: readonly (readonly [string | null, string])[] = [
			[await seedInvite(ready, ended), "invite_unavailable"],
			[await seedInvite(ready, usedUp), "invite_unavailable"],
			[await seedInvite(ready, disabled), "invite_unavailable"],
			[await seedInvite(ready, ownerRole), "invite_unavailable"],
			[await seedInvite(ready, { email: otherEmail }), "invite_email_mismatch"],
			[
				await seedInvite(ready, { ...usedUp, email: otherEmail }),
				"invite_email_mismatch",
			],
			[
				await seedInvite(ready, { ...ended, email: otherEmail }),
				"invite_unavailable",
			],
			[
				await seedInvite(ready, { ...disabled, email: otherEmail }),
				"invite_unavailable",
			],
			[syntheticInviteToken(), "invite_unavailable"],
			["not a token", "invite_unavailable"],
			["", "invite_unavailable"],
			["a".repeat(129), "invite_unavailable"],
			[null, "invite_unavailable"],
		];

		for (const [token, reason] of refusals) {
			await expectRefused(ready.nonmember, token, reason);
			const redemption = await ready.nonmember.rpc("accept_trip_invite", {
				p_token: token,
			});
			expect(redemption.error?.message).toBe(reason);
		}
	});

	it("recognizes an accepted member on live, ended and used up invites", async () => {
		const ready = currentFixture().ready();
		const card = await tripCard(ready);

		for (const state of [{}, ended, usedUp, { ...ended, ...usedUp }]) {
			const shown = await preview(ready.c, await seedInvite(ready, state));
			expect(shown.error).toBeNull();
			expect(shown.data).toEqual({
				...card,
				is_member: true,
				trip_id: ready.tripId,
			});
		}
	});

	it("still refuses an accepted member a disabled, owner-role or wrong-email invite", async () => {
		const ready = currentFixture().ready();
		const email = await emailFor(ready, ready.nonmemberId);

		for (const state of [disabled, ownerRole, { ...disabled, email }]) {
			await expectRefused(
				ready.c,
				await seedInvite(ready, state),
				"invite_unavailable",
			);
		}
		for (const state of [{ email }, { ...ended, email }, { ...usedUp, email }]) {
			await expectRefused(
				ready.c,
				await seedInvite(ready, state),
				"invite_email_mismatch",
			);
		}
	});

	it("treats pending and departed people as strangers", async () => {
		const ready = currentFixture().ready();
		const card = await tripCard(ready);
		const invited = await ready.admin.from("trip_members").insert({
			trip_id: ready.tripId,
			user_id: ready.pendingId,
			role: "viewer",
			status: "pending",
		});
		expect(invited.error).toBeNull();
		// Leaving deletes the membership row; there is no departed status.
		const left = await ready.c
			.from("trip_members")
			.delete()
			.eq("trip_id", ready.tripId)
			.eq("user_id", ready.cId);
		expect(left.error).toBeNull();
		const remaining = await ready.admin
			.from("trip_members")
			.select("user_id")
			.eq("trip_id", ready.tripId)
			.eq("user_id", ready.cId);
		expect(remaining.error).toBeNull();
		expect(remaining.data).toEqual([]);

		const live = await seedInvite(ready);
		const refused = [
			await seedInvite(ready, ended),
			await seedInvite(ready, usedUp),
		];
		for (const client of [ready.pending, ready.c]) {
			const shown = await preview(client, live);
			expect(shown.error).toBeNull();
			expect(shown.data).toEqual({ ...card, is_member: false });
			for (const token of refused) {
				await expectRefused(client, token, "invite_unavailable");
			}
		}
	});
});

function preview(client: SupabaseClient, token: string | null) {
	return client.rpc("preview_trip_invite", { p_token: token });
}

async function expectRefused(
	client: SupabaseClient,
	token: string | null,
	reason: string,
): Promise<void> {
	const refused = await preview(client, token);
	expect(refused.data).toBeNull();
	expect(refused.error).toMatchObject({
		code: "P0001",
		message: reason,
		details: null,
		hint: null,
	});
}

async function seedInvite(
	ready: ReadyPrivacyFixture,
	state: InviteState = {},
): Promise<string> {
	const token = syntheticInviteToken();
	const created = await ready.admin.from("trip_invites").insert({
		trip_id: ready.tripId,
		token,
		role: "viewer",
		created_by: ready.bId,
		...state,
	});
	expect(created.error).toBeNull();
	return token;
}

async function tripCard(ready: ReadyPrivacyFixture) {
	const trip = await ready.admin
		.from("trips")
		.select("title,start_date,end_date")
		.eq("id", ready.tripId)
		.single();
	expect(trip.error).toBeNull();
	return trip.data;
}

async function storedState(ready: ReadyPrivacyFixture, token: string) {
	const [invite, members] = await Promise.all([
		ready.admin.from("trip_invites").select("*").eq("token", token).single(),
		ready.admin
			.from("trip_members")
			.select("*")
			.eq("trip_id", ready.tripId)
			.order("id"),
	]);
	expect(invite.error).toBeNull();
	expect(members.error).toBeNull();
	return { invite: invite.data, members: members.data };
}

function currentFixture(): PrivacyFixture {
	if (fixture === undefined) {
		throw new TypeError("trip_invite_preview_fixture_unavailable");
	}
	return fixture;
}
