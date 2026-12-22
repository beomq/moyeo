import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { resolve } from "node:path";
import {
	requireSeed,
	seedPrivateExpense,
} from "./expense_privacy_contract_support";
import { PrivacyFixture } from "./expense_privacy_fixture";
import { readLocalSupabaseStatus } from "./local_supabase_status";

const edgePort = 18080;
const edgeUrl = `http://127.0.0.1:${edgePort}`;
const visionPort = 18081;

async function accessToken(
	client: ReturnType<PrivacyFixture["ready"]>["a"],
): Promise<string> {
	const { data, error } = await client.auth.getSession();
	expect(error).toBeNull();
	const token = data.session?.access_token;
	if (token === undefined) throw new TypeError("synthetic_session_missing");
	return token;
}

async function waitForEdge(): Promise<void> {
	for (let attempt = 0; attempt < 30; attempt += 1) {
		try {
			if ((await fetch(edgeUrl)).status === 405) return;
		} catch (error) {
			if (!(error instanceof Error)) throw error;
		}
		await Bun.sleep(100);
	}
	throw new TypeError("local_edge_function_unavailable");
}

function ocrRequest(
	receiptId: string,
	token?: string,
	body: object = { receiptId },
): Request {
	return new Request(edgeUrl, {
		method: "POST",
		headers: {
			"content-type": "application/json",
			...(token === undefined ? {} : { authorization: `Bearer ${token}` }),
		},
		body: JSON.stringify(body),
	});
}

describe("Todo 8 local OCR Edge HTTP authorization", () => {
	const fixture = new PrivacyFixture();
	let edge: ReturnType<typeof Bun.spawn> | null = null;
	let vision: ReturnType<typeof Bun.serve> | null = null;

	beforeAll(async () => {
		const status = readLocalSupabaseStatus();
		vision = Bun.serve({
			port: visionPort,
			fetch: () =>
				Response.json({
					responses: [
						{ fullTextAnnotation: { text: "상호\n2026-01-01\n합계 1200" } },
					],
				}),
		});
		edge = Bun.spawn(
			[
				"deno",
				"run",
				"--allow-env",
				"--allow-net",
				"--allow-read",
				"supabase/functions/ocr-receipt/index.ts",
			],
			{
				cwd: resolve(import.meta.dir, "../../.."),
				stdout: "pipe",
				stderr: "pipe",
				env: {
					...process.env,
					SUPABASE_URL: status.apiUrl.href,
					SUPABASE_ANON_KEY: status.anonKey,
					GOOGLE_VISION_API_KEY: "local-test-key",
					OCR_VISION_ENDPOINT: `http://127.0.0.1:${visionPort}/annotate`,
					PORT: String(edgePort),
				},
			},
		);
		await waitForEdge();
		await fixture.initialize();
	}, 60_000);

	afterAll(async () => {
		if (edge !== null) {
			edge.kill();
			await edge.exited;
		}
		vision?.stop(true);
		expect(await fixture.cleanup()).toBe(0);
	}, 60_000);

	it("accepts A-private receipt ID for A and denies B, anon, and arbitrary URI without disclosure", async () => {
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
			.upload(objectPath, new Uint8Array([6, 2, 6, 4]), {
				contentType: "image/jpeg",
			});
		expect(objectWrite.error).toBeNull();
		await fixture.trackObject(objectPath);
		const [aToken, bToken] = await Promise.all([
			accessToken(ready.a),
			accessToken(ready.b),
		]);

		// When
		const [creator, owner, anonymous, arbitraryUri] = await Promise.all([
			fetch(ocrRequest(receiptId, aToken)),
			fetch(ocrRequest(receiptId, bToken)),
			fetch(ocrRequest(receiptId)),
			fetch(
				ocrRequest(receiptId, aToken, {
					receiptId,
					imageUri: "https://example.invalid/receipt.jpg",
				}),
			),
		]);
		const [creatorBody, ownerBody, anonymousBody] = await Promise.all([
			creator.text(),
			owner.text(),
			anonymous.text(),
		]);

		// Then
		expect(creator.status).toBe(200);
		expect(creatorBody).not.toContain(objectPath);
		expect(creatorBody).not.toContain(receiptId);
		expect(owner.status).toBe(404);
		expect(anonymous.status).toBe(404);
		expect(ownerBody).toBe(anonymousBody);
		expect(arbitraryUri.status).toBe(400);
	});
});
