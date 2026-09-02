import { afterEach, beforeEach, describe, expect, it } from "bun:test";
import { PrivacyFixture } from "./expense_privacy_fixture";
import { issueInvite } from "./invite_test_support";

let fixture: PrivacyFixture | undefined;

describe("Task 5 invite revocation capability scope", () => {
	beforeEach(async () => {
		fixture = new PrivacyFixture();
		await fixture.initialize();
	}, 60_000);

	afterEach(async () => {
		expect(await currentFixture().cleanup()).toBe(0);
		fixture = undefined;
	}, 60_000);

	it("limits revocation to the trip owner and the issued token capability", async () => {
		const ready = currentFixture().ready();
		const token = await issueInvite(ready.b, {
			tripId: ready.tripId,
			role: "viewer",
		});
		const otherTripId = crypto.randomUUID();
		await currentFixture().trackExtraTrip(otherTripId);
		const otherTrip = await ready.admin.from("trips").insert({
			id: otherTripId,
			title: "task5 cross-trip fixture",
			start_date: "2026-01-01",
			end_date: "2026-01-02",
			base_currency: "KRW",
			created_by: ready.nonmemberId,
		});
		expect(otherTrip.error).toBeNull();

		const [editorRevoke, crossTripRevoke, crossTripIssue] = await Promise.all([
			ready.a.rpc("revoke_trip_invite", {
				p_trip_id: ready.tripId,
				p_token: token,
			}),
			ready.b.rpc("revoke_trip_invite", {
				p_trip_id: otherTripId,
				p_token: token,
			}),
			ready.b.rpc("create_trip_invite", {
				p_trip_id: otherTripId,
				p_role: "viewer",
			}),
		]);
		for (const attempt of [editorRevoke, crossTripRevoke, crossTripIssue]) {
			expect(attempt.error).not.toBeNull();
			expect(attempt.data).toBeNull();
		}

		const ownerRevoke = await ready.b.rpc("revoke_trip_invite", {
			p_trip_id: ready.tripId,
			p_token: token,
		});
		expect(ownerRevoke.error).toBeNull();
		expect(ownerRevoke.data).toBeNull();
		const redemption = await ready.nonmember.rpc("accept_trip_invite", {
			p_token: token,
		});
		expect(redemption.error).not.toBeNull();
		expect(redemption.data).toBeNull();
	});
});

function currentFixture(): PrivacyFixture {
	if (fixture === undefined) {
		throw new TypeError("task5_fixture_unavailable");
	}
	return fixture;
}
