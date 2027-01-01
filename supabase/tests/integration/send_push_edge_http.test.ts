import { afterAll, beforeAll, describe, expect, it } from "bun:test";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { resolvePushEdgePort } from "../../functions/send-push/edge_server_options.ts";
import { waitForStreamMatch } from "./global_trip_test_support";
import { readLocalSupabaseStatus } from "./local_supabase_status";
import { clientOptions, createSyntheticUser, signInSyntheticUser } from "./privacy_test_support";

type Person = { readonly id: string; readonly client: SupabaseClient; readonly token: string };
type FcmPush = {
	readonly token: string;
	readonly notification: { readonly title: string; readonly body: string };
	readonly data: { readonly url: string };
};

const repo = decodeURIComponent(new URL("../../..", import.meta.url).pathname);
const edges: ReturnType<typeof Bun.spawn>[] = [];
const people: string[] = [];
const pushes: FcmPush[] = [];
const gone = `gone-${crypto.randomUUID()}`;
let google: ReturnType<typeof Bun.serve>;
let admin: SupabaseClient;
let edgeUrl: string;
let keylessUrl: string;

async function syntheticServiceAccount(): Promise<string> {
	const pair = await crypto.subtle.generateKey(
		{
			name: "RSASSA-PKCS1-v1_5",
			modulusLength: 2048,
			publicExponent: new Uint8Array([1, 0, 1]),
			hash: "SHA-256",
		},
		true,
		["sign", "verify"],
	);
	const der = Buffer.from(await crypto.subtle.exportKey("pkcs8", pair.privateKey));
	return JSON.stringify({
		client_email: "push@example.invalid",
		private_key: `-----BEGIN PRIVATE KEY-----\n${der.toString("base64")}\n-----END PRIVATE KEY-----\n`,
		project_id: "synthetic",
	});
}

async function startEdge(serviceAccount: string | undefined): Promise<string> {
	const status = readLocalSupabaseStatus();
	const edge = Bun.spawn(
		[
			"deno",
			"run",
			"--allow-env",
			"--allow-net",
			"--allow-read",
			"supabase/tests/deno/send_push_with_fake_fcm.ts",
		],
		{
			cwd: repo,
			stdout: "pipe",
			stderr: "pipe",
			env: {
				...process.env,
				PORT: "0",
				SUPABASE_URL: status.apiUrl.href,
				SUPABASE_SERVICE_ROLE_KEY: status.serviceRoleKey,
				FAKE_GOOGLE_URL: google.url.href,
				FIREBASE_SERVICE_ACCOUNT_KEY: serviceAccount,
			},
		},
	);
	edges.push(edge);
	const listening = await waitForStreamMatch(
		edge.stderr,
		/^Listening on (https?:\/\/\S+)/m,
		30_000,
		"local_send_push_edge_unavailable",
	);
	const liveUrl = new URL(listening.match[1] ?? "");
	liveUrl.hostname = "127.0.0.1";
	return liveUrl.origin;
}

function pushRequest(body: object, token?: string, url = edgeUrl): Request {
	return new Request(url, {
		method: "POST",
		headers: {
			"content-type": "application/json",
			...(token === undefined ? {} : { authorization: `Bearer ${token}` }),
		},
		body: JSON.stringify(body),
	});
}

async function person(): Promise<Person> {
	const status = readLocalSupabaseStatus();
	const user = await createSyntheticUser(admin, "send-push", crypto.randomUUID());
	people.push(user.id);
	const client = createClient(status.apiUrl.origin, status.anonKey, clientOptions);
	await signInSyntheticUser(client, user.credentials);
	const session = await client.auth.getSession();
	return { id: user.id, client, token: session.data.session?.access_token ?? "" };
}

async function addPhone(owner: Person, endpoint: string) {
	const added = await owner.client.from("push_subscriptions")
		.insert({ user_id: owner.id, endpoint, auth: "fcm", p256dh: "fcm" });
	expect(added.status).toBe(201);
}

/** A trip of [owner] that [joiner] has just joined by the invite link. */
async function joinedTrip(owner: Person, joiner: Person): Promise<string> {
	const created = await owner.client.rpc("create_trip_with_owner", {
		p_title: "push fixture", p_start_date: "2026-01-01", p_end_date: "2026-01-02",
		p_description: "{}", p_base_currency: "KRW", p_gphotos_album_url: "",
	});
	const tripId = String(created.data);
	const token = `push-${crypto.randomUUID()}`;
	const invited = await admin.from("trip_invites").insert({
		trip_id: tripId, token, role: "editor", created_by: owner.id, max_uses: 5,
		expires_at: new Date(Date.now() + 3_600_000).toISOString(),
	});
	expect(invited.status).toBe(201);
	const joined = await joiner.client.rpc("accept_trip_invite", { p_token: token });
	expect(joined.data).toBe(tripId);
	return tripId;
}

describe("send-push over HTTP", () => {
	beforeAll(async () => {
		expect(resolvePushEdgePort(new Map())).toBe(8000);
		expect(resolvePushEdgePort(new Map([["PORT", "0"]]))).toBe(0);
		for (const malformed of ["", " ", "not-a-port"] as const) {
			expect(() =>
				resolvePushEdgePort(new Map([["PORT", malformed]])),
			).toThrow("invalid_send_push_edge_port");
		}
		google = Bun.serve({
			hostname: "127.0.0.1",
			port: 0,
			async fetch(request) {
				if (new URL(request.url).pathname === "/token") {
					return Response.json({ access_token: "synthetic" });
				}
				const { message } = await request.json() as { readonly message: FcmPush };
				pushes.push(message);
				return message.token === gone
					? Response.json({ error: { details: [{ errorCode: "UNREGISTERED" }] } }, { status: 404 })
					: Response.json({ name: "synthetic" });
			},
		});
		const status = readLocalSupabaseStatus();
		admin = createClient(status.apiUrl.origin, status.serviceRoleKey, clientOptions);
		edgeUrl = await startEdge(await syntheticServiceAccount());
		keylessUrl = await startEdge(undefined);
	}, 60_000);

	afterAll(async () => {
		for (const edge of edges) {
			edge.kill();
			await edge.exited;
		}
		await google?.stop(true);
		await admin.from("trips").delete().in("created_by", people);
		const removed = await Promise.all(people.map((id) => admin.auth.admin.deleteUser(id)));
		expect(removed.filter((result) => result.error !== null)).toHaveLength(0);
	}, 60_000);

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

	it("tells the phones of the others about a join, once", async () => {
		// Given
		const [owner, joiner, outsider] = [await person(), await person(), await person()];
		const phone = `phone-${crypto.randomUUID()}`;
		await addPhone(owner, phone);
		await addPhone(owner, gone);
		await addPhone(joiner, `joiner-${crypto.randomUUID()}`);
		const tripId = await joinedTrip(owner, joiner);

		// When
		const refused = await fetch(pushRequest({ tripId }, outsider.token));
		const keyless = await fetch(pushRequest({ tripId }, joiner.token, keylessUrl));
		const beforeKey = pushes.length;
		const calls = await Promise.all([1, 2, 3].map(() => fetch(pushRequest({ tripId }, joiner.token))));

		// Then
		expect(refused.status).toBe(404);
		expect(keyless.status).toBe(503);
		expect(await keyless.json()).toEqual({ error: "push_not_configured" });
		expect(beforeKey).toBe(0);
		expect(calls.map((call) => call.status)).toEqual([202, 202, 202]);
		expect(pushes.map((push) => push.token).sort()).toEqual([gone, phone].sort());
		expect(pushes.find((push) => push.token === phone)).toMatchObject({
			notification: { title: "새 멤버" },
			data: { url: `/trips/${tripId}` },
		});
		const phones = await owner.client.from("push_subscriptions").select("endpoint");
		expect(phones.data).toEqual([{ endpoint: phone }]);
		const list = await owner.client.from("notifications").select("type,is_read,url");
		expect(list.data).toEqual([{ type: "member_join", is_read: false, url: `/trips/${tripId}` }]);
	}, 60_000);
});
