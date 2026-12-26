import { afterAll, beforeAll, expect, it } from "bun:test";
import { GlobalTripFixture } from "./global_trip_test_support";
import { readLocalSupabaseStatus } from "./local_supabase_status";

const roles = ["owner", "viewer", "former", "stranger", "anonymous"] as const;
type Role = (typeof roles)[number];
const kinds = ["covers", "oldTripCovers", "oldCovers", "photos", "places", "shopping", "receipts", "avatars"] as const;
type Kind = (typeof kinds)[number];

const fixture = new GlobalTripFixture();
const paths = {} as Record<Kind, string>;

beforeAll(async () => {
	await fixture.initialize();
	const { admin, owner, editor, trip } = fixture.ready();
	const receiptId = crypto.randomUUID();
	Object.assign(paths, {
		covers: `trips/${trip.id}/cover_1.jpg`,
		oldTripCovers: `covers/${trip.id}/a.jpg`,
		oldCovers: "covers/loose.jpg",
		photos: `trips/${trip.id}/photos/a.jpg`,
		places: `trips/${trip.id}/places/a.jpg`,
		shopping: `shopping/${trip.id}/${crypto.randomUUID()}/a.jpg`,
		receipts: `trips/${trip.id}/receipts/${receiptId}/a.jpg`,
		avatars: `avatars/${owner.id}/a.jpg`,
	});
	const expense = await owner.client.rpc("create_expense_v2", {
		p_trip_id: trip.id, p_schedule_id: null, p_place_id: null, p_title: "meal",
		p_original_amount_minor: 100, p_original_currency: "KRW", p_base_amount_minor: 100,
		p_fx_to_base: 1, p_fx_kind: "same_currency", p_provider: null, p_quoted_at: null,
		p_rate_date: null, p_fetched_at: null, p_paid_by: owner.id, p_expense_date: "2026-09-01",
		p_memo: "{}", p_usage_type: "shared", p_participant_ids: [owner.id],
		p_participant_amounts_minor: [100], p_idempotency_key: crypto.randomUUID(),
	});
	expect(expense.error).toBeNull();
	const receipt = await owner.client.from("receipts").insert({
		id: receiptId, trip_id: trip.id, expense_id: expense.data, image_url: paths.receipts, created_by: owner.id,
	});
	expect(receipt.error).toBeNull();
	for (const kind of kinds) {
		await fixture.trackObject(paths[kind]);
		const put = await admin.storage.from("trip-assets").upload(paths[kind], new Blob(["synthetic"]));
		expect(put.error).toBeNull();
	}
	const left = await editor.client.from("trip_members").delete().eq("trip_id", trip.id).eq("user_id", editor.id).select("id");
	expect(left.data).toHaveLength(1);
}, 60_000);

afterAll(async () => {
	await fixture.ready().admin.storage.updateBucket("trip-assets", { public: false });
	expect(await fixture.cleanup()).toBe(0);
}, 60_000);

function client(role: Role) {
	const ready = fixture.ready();
	return {
		owner: ready.owner.client, viewer: ready.viewer.client, former: ready.editor.client,
		stranger: ready.outsider.client, anonymous: ready.anonymous,
	}[role];
}

/** Who the read rules let in; a public bucket hands out the bytes past them. */
function mayRead(role: Role, kind: Kind): boolean {
	if (role === "anonymous") return false;
	if (kind === "avatars" || kind === "oldCovers") return true;
	return role === "owner" || role === "viewer";
}

for (const isPublic of [true, false]) {
	it(`bucket ${isPublic ? "public" : "private"}: every kind, role and request`, async () => {
		const { admin } = fixture.ready();
		expect((await admin.storage.updateBucket("trip-assets", { public: isPublic })).error).toBeNull();
		const api = readLocalSupabaseStatus().apiUrl.href.replace(/\/$/, "");
		const status = async (url: string) => (await fetch(url)).status;
		const seen: string[] = [];
		const wanted: string[] = [];
		const signed: { key: string; url: string }[] = [];
		for (const kind of kinds) {
			for (const role of roles) {
				const bucket = client(role).storage.from("trip-assets");
				const open = await status(`${api}/storage/v1/object/public/trip-assets/${paths[kind]}`);
				const download = (await bucket.download(paths[kind])).error === null;
				const cut = paths[kind].lastIndexOf("/");
				const list = ((await bucket.list(paths[kind].slice(0, cut))).data ?? [])
					.some((entry) => entry.name === paths[kind].slice(cut + 1));
				const long = await bucket.createSignedUrl(paths[kind], 60);
				const timed = long.data === null ? "refused" : String(await status(long.data.signedUrl));
				const short = await bucket.createSignedUrl(paths[kind], 1);
				if (short.data !== null) signed.push({ key: `${kind} ${role}`, url: short.data.signedUrl });
				seen.push(`${kind} ${role}: public=${open} download=${download} list=${list} timed=${timed}`);
				const may = mayRead(role, kind);
				wanted.push(`${kind} ${role}: public=${isPublic ? 200 : 400} download=${isPublic || may} list=${may} timed=${may ? 200 : "refused"}`);
			}
		}
		// Expiry is what is under test: there is no event to wait for.
		await Bun.sleep(2_500);
		const expired = await Promise.all(signed.map(async (link) => `${link.key} ${await status(link.url)}`));
		console.log(`MATRIX ${isPublic ? "public" : "private"}\n${seen.join("\n")}\nexpired: ${expired.join(", ")}`);
		expect(seen).toEqual(wanted);
		expect(expired.filter((line) => !line.endsWith(" 400"))).toEqual([]);
	}, 90_000);
}