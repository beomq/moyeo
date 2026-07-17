import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import {
	requireSeed,
	seedPrivateExpense,
} from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";
import { readLocalSupabaseStatus } from "./local_supabase_status";

const webPort = 3100;
const webUrl = `http://127.0.0.1:${webPort}`;

async function accessToken(
	client: ReturnType<PrivacyFixture["ready"]>["a"],
): Promise<string> {
	const { data, error } = await client.auth.getSession();
	expect(error).toBeNull();
	const token = data.session?.access_token;
	if (token === undefined) throw new TypeError("synthetic_session_missing");
	return token;
}

async function waitForWeb(): Promise<void> {
	for (let attempt = 0; attempt < 60; attempt += 1) {
		try {
			if ((await fetch(`${webUrl}/api/not-ready`)).status > 0) return;
		} catch (error) {
			if (!(error instanceof Error)) throw error;
		}
		await Bun.sleep(100);
	}
	throw new TypeError("local_web_server_unavailable");
}

function requestWithToken(
	token: string,
	tripId: string,
	receiptId: string,
): Request {
	return new Request(`${webUrl}/api/trips/${tripId}/receipts/${receiptId}`, {
		headers: { authorization: `Bearer ${token}` },
	});
}

describe("Todo 8 authenticated receipt stream route", () => {
	const fixture = new PrivacyFixture();
	let web: ReturnType<typeof Bun.spawn> | null = null;

	beforeAll(async () => {
		const status = readLocalSupabaseStatus();
		web = Bun.spawn(
			[
				"bun",
				"run",
				"dev",
				"--",
				"--hostname",
				"127.0.0.1",
				"--port",
				String(webPort),
			],
			{
				cwd: "/Users/beomseok/Desktop/프로젝트/trip/apps/web",
				stdout: "pipe",
				stderr: "pipe",
				env: {
					...process.env,
					NEXT_PUBLIC_SUPABASE_URL: status.apiUrl.href,
					NEXT_PUBLIC_SUPABASE_ANON_KEY: status.anonKey,
					NEXT_TELEMETRY_DISABLED: "1",
				},
			},
		);
		await waitForWeb();
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		if (web !== null) {
			web.kill();
			await web.exited;
		}
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("streams A-private bytes for A and gives B plus invalid bearer the same denial", async () => {
		// Given
		const ready = fixture.ready();
		const expenseId = requireSeed(await seedPrivateExpense(ready, "a"));
		const receiptId = crypto.randomUUID();
		const objectPath = `trips/${ready.tripId}/receipts/${receiptId}/receipt.jpg`;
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
			.upload(objectPath, new Uint8Array([1, 6, 1, 8]), {
				contentType: "image/jpeg",
			});
		expect(objectWrite.error).toBeNull();
		await fixture.trackObject(objectPath);
		const [aToken, bToken] = await Promise.all([
			accessToken(ready.a),
			accessToken(ready.b),
		]);

		// When
		const [creator, owner, anonymous] = await Promise.all([
			fetch(requestWithToken(aToken, ready.tripId, receiptId)),
			fetch(requestWithToken(bToken, ready.tripId, receiptId)),
			fetch(requestWithToken("invalid-token", ready.tripId, receiptId)),
		]);

		// Then
		expect(creator.status).toBe(200);
		expect(creator.headers.get("cache-control")).toBe(
			"private, no-store, max-age=0",
		);
		expect(new Uint8Array(await creator.arrayBuffer())).toEqual(
			new Uint8Array([1, 6, 1, 8]),
		);
		expect(owner.status).toBe(404);
		expect(anonymous.status).toBe(404);
		expect(await owner.text()).toBe(await anonymous.text());
		expect(owner.headers.get("location")).toBeNull();
	});
});
