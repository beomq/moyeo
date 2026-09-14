import { GlobalTripFixture } from "./global_trip_test_support";

describe("personal itinerary preferences", () => {
	const fixture = new GlobalTripFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("rejects direct writes and enforces trip bounds through the self RPC", async () => {
		const ready = fixture.ready();

		const direct = await ready.viewer.client
			.from("personal_itinerary_preferences")
			.insert({
				trip_id: ready.trip.id,
				user_id: ready.viewer.id,
				start_date: "2026-08-31",
				end_date: "2026-09-02",
			});
		expect(direct.error?.code).toBe("42501");

		const outside = await ready.viewer.client.rpc("set_my_personal_itinerary", {
			p_trip_id: ready.trip.id,
			p_start_date: "2026-08-31",
			p_end_date: "2026-09-02",
		});
		expect(outside.error?.message).toContain("personal_itinerary_outside_trip");

		const valid = await ready.viewer.client.rpc("set_my_personal_itinerary", {
			p_trip_id: ready.trip.id,
			p_start_date: "2026-09-02",
			p_end_date: "2026-09-04",
		});
		expect(valid.error).toBeNull();
		expect(valid.data).toMatchObject({
			trip_id: ready.trip.id,
			user_id: ready.viewer.id,
			start_date: "2026-09-02",
			end_date: "2026-09-04",
		});

		const directUpdate = await ready.viewer.client
			.from("personal_itinerary_preferences")
			.update({ start_date: "2026-08-31" })
			.eq("trip_id", ready.trip.id)
			.eq("user_id", ready.viewer.id);
		expect(directUpdate.error?.code).toBe("42501");
	});

	it("allows accepted viewers to persist only their own row and rejects pending members", async () => {
		const ready = fixture.ready();
		const pending = await ready.admin.from("trip_members").insert({
			trip_id: ready.trip.id,
			user_id: ready.outsider.id,
			role: "viewer",
			status: "pending",
			joined_at: null,
		});
		expect(pending.error).toBeNull();

		const denied = await ready.outsider.client.rpc("set_my_personal_itinerary", {
			p_trip_id: ready.trip.id,
			p_start_date: "2026-09-02",
			p_end_date: "2026-09-04",
		});
		expect(denied.error?.message).toContain(
			"personal_itinerary_member_not_accepted",
		);

		const viewer = await ready.viewer.client.rpc("set_my_personal_itinerary", {
			p_trip_id: ready.trip.id,
			p_start_date: null,
			p_end_date: null,
		});
		expect(viewer.error).toBeNull();
		expect(viewer.data).toMatchObject({
			trip_id: ready.trip.id,
			user_id: ready.viewer.id,
			start_date: null,
			end_date: null,
		});

		const visible = await ready.viewer.client
			.from("personal_itinerary_preferences")
			.select("trip_id,user_id,start_date,end_date")
			.eq("trip_id", ready.trip.id);
		expect(visible.error).toBeNull();
		expect(visible.data).toEqual([
			{
				trip_id: ready.trip.id,
				user_id: ready.viewer.id,
				start_date: null,
				end_date: null,
			},
		]);
	});
});
