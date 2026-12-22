import { afterAll, beforeAll, expect, it } from "bun:test";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { withOwnedStack } from "../../scripts/moyeo_qa";
import { readLocalSupabaseStatus } from "./local_supabase_status";
import { clientOptions, createSyntheticUser, signInSyntheticUser } from "./privacy_test_support";

const table = "push_subscriptions";
const ids: string[] = [];
let admin: SupabaseClient;
let anonymous: SupabaseClient;
type Actor = { readonly id: string; readonly client: SupabaseClient };
let a: Actor;
let b: Actor;

beforeAll(async () => {
	const stack = withOwnedStack(
		Bun.env.MOYEO_LOCAL_SUPABASE_WORKDIR,
		() => readLocalSupabaseStatus(),
		(owned) => owned,
	);
	admin = createClient(stack.apiUrl.origin, stack.serviceRoleKey, clientOptions);
	const publicClient = () => createClient(stack.apiUrl.origin, stack.anonKey, clientOptions);
	anonymous = publicClient();
	async function actor(): Promise<Actor> {
		const user = await createSyntheticUser(admin, "push-test", crypto.randomUUID());
		ids.push(user.id);
		const client = publicClient();
		await signInSyntheticUser(client, user.credentials);
		return { client, id: user.id };
	}
	a = await actor();
	b = await actor();
}, 60_000);

afterAll(async () => {
	const cleanup = await Promise.all(ids.map((id) => admin.auth.admin.deleteUser(id)));
	expect(cleanup.filter((result) => result.error !== null)).toHaveLength(0);
}, 60_000);

function subscription(actor: Actor, endpoint: string) {
	return { user_id: actor.id, endpoint, auth: "fcm", p256dh: "fcm" };
}

async function visible(client: SupabaseClient, endpoints: readonly string[]) {
	const result = await client.from(table).select("endpoint").in("endpoint", endpoints)
		.order("endpoint");
	expect(result.error?.code).toBeUndefined();
	return result.data;
}

it("switch-users: removing one FCM installation preserves the second and B's rows", async () => {
	const local = `synthetic-a-${crypto.randomUUID()}`;
	const other = `synthetic-b-${crypto.randomUUID()}`;
	const fresh = `synthetic-c-${crypto.randomUUID()}`;
	const all = [local, other, fresh];
	expect((await a.client.from(table).insert([
		subscription(a, local), subscription(a, other),
	])).status).toBe(201);
	expect((await b.client.from(table).insert(subscription(b, fresh))).status).toBe(201);
	expect(await visible(a.client, all)).toEqual([{ endpoint: local }, { endpoint: other }]);
	expect(await visible(b.client, all)).toEqual([{ endpoint: fresh }]);

	const removed = await a.client.from(table).delete().eq("user_id", a.id)
		.eq("endpoint", local).eq("auth", "fcm").eq("p256dh", "fcm").select("endpoint");

	expect(removed.data).toEqual([{ endpoint: local }]);
	expect(await visible(admin, all)).toEqual([{ endpoint: other }, { endpoint: fresh }]);
});

it("late-token: a duplicate cannot be claimed, overwritten or deleted by another viewer", async () => {
	const endpoint = `synthetic-${crypto.randomUUID()}`;
	expect((await a.client.from(table).insert(subscription(a, endpoint))).status).toBe(201);
	const collision = await b.client.from(table).insert(subscription(b, endpoint));
	expect(collision.error?.code).toBe("23505");
	expect(await visible(b.client, [endpoint])).toEqual([]);
	const steal = await b.client.from(table).upsert(subscription(b, endpoint), { onConflict: "endpoint" });
	expect(steal.error?.code).toBe("42501");
	const remove = await b.client.from(table).delete().eq("endpoint", endpoint).select("id");
	expect(remove.data).toEqual([]);
	const forged = await anonymous.from(table).insert(subscription(a, `synthetic-${crypto.randomUUID()}`));
	expect([401, 403]).toContain(forged.status);
	expect(await visible(a.client, [endpoint])).toEqual([{ endpoint }]);
});

it("switch-users: another viewer cannot mark or delete a notification", async () => {
	const id = crypto.randomUUID();
	const inserted = await admin.from("notifications").insert({
		id, user_id: a.id, title: "synthetic", dedupe_key: id,
	});
	expect(inserted.status).toBe(201);
	const update = await b.client.from("notifications").update({ is_read: true }).eq("id", id).select("id");
	const remove = await b.client.from("notifications").delete().eq("id", id).select("id");
	expect(update.data).toEqual([]);
	expect(remove.data).toEqual([]);
	const own = await a.client.from("notifications").select("is_read").eq("id", id).single();
	expect(own.data).toEqual({ is_read: false });
});
