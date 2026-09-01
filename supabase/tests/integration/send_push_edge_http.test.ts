import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { readLocalSupabaseStatus } from "./local_supabase_status";

const edgePort = 8000;
const edgeUrl = `http://127.0.0.1:${edgePort}`;

async function waitForEdge(
	processHandle: Bun.Subprocess<"ignore", "pipe", "pipe">,
): Promise<void> {
	const reader = processHandle.stderr.getReader();
	const decoder = new TextDecoder();
	const started = async (): Promise<void> => {
		let output = "";
		while (!output.includes("Listening on")) {
			const chunk = await reader.read();
			if (chunk.done) throw new TypeError("local_send_push_edge_exited");
			output += decoder.decode(chunk.value, { stream: true });
		}
	};
	await Promise.race([
		started(),
		Bun.sleep(30_000).then(() => {
			throw new TypeError("local_send_push_edge_unavailable");
		}),
	]);
	reader.releaseLock();
}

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
					SUPABASE_URL: status.apiUrl.href,
					SUPABASE_ANON_KEY: status.anonKey,
					SUPABASE_SERVICE_ROLE_KEY: status.serviceRoleKey,
				},
			},
		);
		await waitForEdge(edge);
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
