import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { PrivacyFixture } from "./expense_privacy_fixture";

describe("Todo 7 nonreceipt storage namespace preservation", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("preserves avatar writes and lets only signed-in users read them", async () => {
		// Given
		const ready = fixture.ready();
		const objectPath = `avatars/${ready.aId}/${crypto.randomUUID()}.bin`;
		await fixture.trackObject(objectPath);

		// When
		const upload = await ready.a.storage
			.from("trip-assets")
			.upload(objectPath, new Blob(["avatar"]));
		const update = await ready.a.storage
			.from("trip-assets")
			.update(objectPath, new Blob(["avatar-update"]));
		const [signedIn, anonymous] = await Promise.all([
			ready.b.storage.from("trip-assets").download(objectPath),
			ready.anonymous.storage.from("trip-assets").download(objectPath),
		]);

		// Then
		expect(upload.error).toBeNull();
		expect(update.error).toBeNull();
		expect(await signedIn.data?.text()).toBe("avatar-update");
		expect(anonymous.data).toBeNull();
		expect(anonymous.error).not.toBeNull();
	});

	it.each([
		"covers",
		"photos",
		"places",
	] as const)("preserves editor write and member read for trip %s objects", async (namespace) => {
		// Given
		const ready = fixture.ready();
		const objectPath = `trips/${ready.tripId}/${namespace}/${crypto.randomUUID()}.bin`;
		await fixture.trackObject(objectPath);

		// When
		const upload = await ready.a.storage
			.from("trip-assets")
			.upload(objectPath, new Blob(["trip-asset"]));
		const update = await ready.a.storage
			.from("trip-assets")
			.update(objectPath, new Blob(["trip-asset-update"]));
		const download = await ready.b.storage
			.from("trip-assets")
			.download(objectPath);

		// Then
		expect(upload.error).toBeNull();
		expect(update.error).toBeNull();
		expect(download.error).toBeNull();
	});

	it("preserves the Flutter legacy trip-cover writer namespace", async () => {
		// Given
		const ready = fixture.ready();
		const objectPath = `trips/${ready.tripId}/cover_${Date.now()}.jpg`;
		await fixture.trackObject(objectPath);

		// When
		const upload = await ready.a.storage
			.from("trip-assets")
			.upload(objectPath, new Blob(["legacy-mobile-cover"]));
		const update = await ready.a.storage
			.from("trip-assets")
			.update(objectPath, new Blob(["legacy-mobile-cover-update"]));
		const download = await ready.c.storage
			.from("trip-assets")
			.download(objectPath);

		// Then
		expect(upload.error).toBeNull();
		expect(update.error).toBeNull();
		expect(download.error).toBeNull();
	});

	it("preserves member shopping writes and owner shopping deletion", async () => {
		// Given
		const ready = fixture.ready();
		const objectPath = `shopping/${ready.tripId}/${crypto.randomUUID()}.bin`;
		await fixture.trackObject(objectPath);

		// When
		const upload = await ready.c.storage
			.from("trip-assets")
			.upload(objectPath, new Blob(["shopping"]));
		const update = await ready.c.storage
			.from("trip-assets")
			.update(objectPath, new Blob(["shopping-update"]));
		const download = await ready.a.storage
			.from("trip-assets")
			.download(objectPath);
		const removal = await ready.b.storage
			.from("trip-assets")
			.remove([objectPath]);

		// Then
		expect(upload.error).toBeNull();
		expect(update.error).toBeNull();
		expect(download.error).toBeNull();
		expect(removal.error).toBeNull();
	});
});
