import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	requireSeed,
	seedPrivateExpense,
} from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";

describe("Todo 7 private receipt storage authorization", () => {
	const fixture = new PrivacyFixture();

	beforeAll(async () => {
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("allows only the creator to download a private receipt object", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));
		const receiptId = crypto.randomUUID();
		const filename = `${crypto.randomUUID()}.bin`;
		const objectPath = `trips/${ready.tripId}/receipts/${receiptId}/${filename}`;
		await fixture.trackObject(objectPath);
		const receiptWrite = await ready.a.from("receipts").insert({
			id: receiptId,
			trip_id: ready.tripId,
			expense_id: expenseId,
			image_url: objectPath,
			created_by: ready.aId,
		});
		expect(receiptWrite.error).toBeNull();
		const objectWrite = await ready.a.storage
			.from("trip-assets")
			.upload(objectPath, new Blob(["synthetic"]));
		expect(objectWrite.error).toBeNull();

		// When
		const downloads = await Promise.all([
			ready.a.storage.from("trip-assets").download(objectPath),
			ready.b.storage.from("trip-assets").download(objectPath),
			ready.c.storage.from("trip-assets").download(objectPath),
			ready.nonmember.storage.from("trip-assets").download(objectPath),
			ready.anonymous.storage.from("trip-assets").download(objectPath),
		]);

		// Then
		expect(downloads.map((download) => download.error === null)).toEqual([
			true,
			false,
			false,
			false,
			false,
		]);
	});

	it("hides a private receipt object from trip-owner listing", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));
		const receiptId = crypto.randomUUID();
		const filename = `${crypto.randomUUID()}.bin`;
		const prefix = `trips/${ready.tripId}/receipts/${receiptId}`;
		const objectPath = `${prefix}/${filename}`;
		await fixture.trackObject(objectPath);
		const receiptWrite = await ready.a.from("receipts").insert({
			id: receiptId,
			trip_id: ready.tripId,
			expense_id: expenseId,
			image_url: objectPath,
			created_by: ready.aId,
		});
		expect(receiptWrite.error).toBeNull();
		const objectWrite = await ready.a.storage
			.from("trip-assets")
			.upload(objectPath, new Blob(["synthetic"]));
		expect(objectWrite.error).toBeNull();

		// When
		const listing = await ready.b.storage
			.from("trip-assets")
			.list(prefix, { search: filename });

		// Then
		expect(listing.error).toBeNull();
		expect(listing.data).toHaveLength(0);
	});

	it("denies a trip owner overwrite of A-private receipt object", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));
		const receiptId = crypto.randomUUID();
		const objectPath = `trips/${ready.tripId}/receipts/${receiptId}/${crypto.randomUUID()}.bin`;
		await fixture.trackObject(objectPath);
		const receiptWrite = await ready.a.from("receipts").insert({
			id: receiptId,
			trip_id: ready.tripId,
			expense_id: expenseId,
			image_url: objectPath,
			created_by: ready.aId,
		});
		expect(receiptWrite.error).toBeNull();
		const objectWrite = await ready.a.storage
			.from("trip-assets")
			.upload(objectPath, new Blob(["synthetic"]));
		expect(objectWrite.error).toBeNull();

		// When
		const mutation = await ready.b.storage
			.from("trip-assets")
			.update(objectPath, new Blob(["replacement"]));

		// Then
		expect(mutation.error).not.toBeNull();
	});

	it("does not list profile pictures to somebody who is not signed in", async () => {
		// Given
		const ready = fixture.ready();
		const folder = `avatars/${ready.aId}`;
		const name = `${crypto.randomUUID()}.bin`;
		await fixture.trackObject(`${folder}/${name}`);
		const write = await ready.a.storage
			.from("trip-assets")
			.upload(`${folder}/${name}`, new Blob(["synthetic"]));
		expect(write.error).toBeNull();

		// When
		const [signedIn, anonymous] = await Promise.all([
			ready.b.storage.from("trip-assets").list(folder),
			ready.anonymous.storage.from("trip-assets").list(folder),
		]);

		// Then
		expect(signedIn.data?.map((entry) => entry.name)).toEqual([name]);
		expect(anonymous.data ?? []).toEqual([]);
	});
});
