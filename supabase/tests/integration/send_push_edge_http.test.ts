import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { resolvePushEdgePort } from "../../functions/send-push/edge_server_options.ts";
import { waitForStreamMatch } from "./global_trip_test_support";
import { readLocalSupabaseStatus } from "./local_supabase_status";

let edgeUrl: string;

function pushRequest(body: object, token?: string): Request {
	return new Request(edgeUrl, {
		method: "POST",
		headers: {
			"content-type": "application/json",
			...(token === undefined ? {} : { authorization: `Bearer ${token}` }),
		},
		body: JSON.stringify(body),
	});
}

describe("send-push Edge HTTP security boundary", () => {
	let edge: ReturnType<typeof Bun.spawn> | null = null;

	beforeAll(async () => {
		expect(resolvePushEdgePort(new Map())).toBe(8000);
		expect(resolvePushEdgePort(new Map([["PORT", "0"]]))).toBe(0);
		for (const malformed of ["", " ", "not-a-port"] as const) {
			expect(() =>
				resolvePushEdgePort(new Map([["PORT", malformed]])),
			).toThrow("invalid_send_push_edge_port");
		}
		const status = readLocalSupabaseStatus();
		edge = Bun.spawn(
			[
				"deno",
				"run",
				"--allow-env",
				"--allow-net",
				"--allow-read",
				"supabase/functions/send-push/index.ts",
			],
			{
				cwd: decodeURIComponent(new URL("../../..", import.meta.url).pathname),
				stdout: "pipe",
				stderr: "pipe",
				env: {
					...process.env,
					PORT: "0",
					SUPABASE_URL: status.apiUrl.href,
					SUPABASE_ANON_KEY: status.anonKey,
					SUPABASE_SERVICE_ROLE_KEY: status.serviceRoleKey,
				},
			},
		);
		const listening = await waitForStreamMatch(
			edge.stderr,
			/^Listening on (https?:\/\/\S+)/m,
			30_000,
			"local_send_push_edge_unavailable",
		);
		const liveUrl = new URL(listening.match[1] ?? "");
		liveUrl.hostname = "127.0.0.1";
		edgeUrl = liveUrl.origin;
	}, 60_000);

	afterAll(async () => {
		if (edge !== null) {
			edge.kill();
			await edge.exited;
		}
	});

	it("hides the endpoint from an unauthenticated arbitrary-recipient request", async () => {
		// Given
		const arbitraryRequest = pushRequest({
			userIds: [crypto.randomUUID()],
			title: "attacker title",
			body: "attacker body",
			url: "https://attacker.example/collect",
		});

		// When
		const response = await fetch(arbitraryRequest);

		// Then
		expect(response.status).toBe(404);
		expect(await response.json()).toEqual({ error: "not_found" });
	});

	it("rejects recipient content and URL fields at the typed request boundary", async () => {
		// Given
		const status = readLocalSupabaseStatus();
		const unsafeRequest = pushRequest(
			{
				tripId: crypto.randomUUID(),
				eventType: "member_join",
				entityId: crypto.randomUUID(),
				dedupeKey: "join-1",
				userIds: [crypto.randomUUID()],
				title: "attacker title",
				body: "attacker body",
				url: "https://attacker.example/collect",
			},
			status.anonKey,
		);

		// When
		const response = await fetch(unsafeRequest);

		// Then
		expect(response.status).toBe(400);
		expect(await response.json()).toEqual({ error: "invalid_request" });
	});
});
