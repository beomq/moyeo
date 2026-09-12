import { mkdir, writeFile } from "node:fs/promises";
import { fileURLToPath } from "node:url";
import { z } from "zod";
import {
	GLOBAL_TRIP_TEST_DATA,
	GlobalTripFixture,
	LocalSqlSession,
	readLocalSupabaseStatus,
	waitForStreamMatch,
	withTimeout,
	type GlobalTripActor,
	type ReadyGlobalTripFixture,
} from "../tests/integration/global_trip_test_support";
import { EventDrivenLockObserver } from "../tests/integration/event_driven_lock_observer";

type Json = null | boolean | number | string | Json[] | { [key: string]: Json };
type HttpProof = {
	readonly requirement: string;
	readonly name: string;
	readonly method: string;
	readonly url: string;
	readonly payload: Json;
	readonly status: number;
	readonly body: Json;
};
type RequirementResult = {
	readonly id: string;
	readonly title: string;
	status: "pass" | "fail";
	assertions: string[];
	error?: string;
};
type GoogleCapture = {
	readonly method: string;
	readonly url: string;
	readonly payload: Json;
	readonly fieldMask: string | null;
};
type RuntimeContext = {
	readonly ready: ReadyGlobalTripFixture;
	readonly tokens: Record<"owner" | "editor" | "viewer" | "outsider", string>;
	readonly cities: Record<string, { city_id: string; country_iso2: string; name: string; latitude: number; longitude: number; timezone: string }>;
	readonly destinations: Record<string, string>;
	readonly stops: Record<string, string>;
	readonly schedules: Record<string, string>;
};

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;
const jsonSchema = z.json();
const jsonObjectSchema = z.record(z.string(), jsonSchema);
const jsonArraySchema = z.array(jsonSchema);
const cityResponseSchema = z.object({
	city_id: z.string().uuid(),
	country_iso2: z.string().length(2),
	name: z.string().min(1),
	latitude: z.number(),
	longitude: z.number(),
	timezone: z.string().min(1),
});
const argv = Bun.argv.slice(2);
if (!argv.includes("--local-only")) throw new TypeError("local_only_required");
const workdir = process.env.MOYEO_LOCAL_SUPABASE_WORKDIR?.trim();
if (!workdir) throw new TypeError("explicit_isolated_workdir_required");
const resolvedWorkdir = fileURLToPath(new URL(`file://${workdir.replace(/\/$/u, "")}/`));
if (resolvedWorkdir === process.cwd() || !resolvedWorkdir.startsWith("/tmp/")) {
	throw new TypeError("isolated_tmp_workdir_required");
}
const evidenceArg = argv.indexOf("--evidence-dir");
const defaultEvidence = fileURLToPath(new URL("../../../../.omo/evidence/global-trip-backend/", import.meta.url));
const evidenceDirectory = evidenceArg < 0 ? defaultEvidence : fileURLToPath(new URL(`file://${argv[evidenceArg + 1]}/`));
const status = readLocalSupabaseStatus();
if (!["127.0.0.1", "localhost"].includes(status.apiUrl.hostname)) throw new TypeError("loopback_api_required");
if (status.databaseUrl !== null && !["127.0.0.1", "localhost"].includes(status.databaseUrl.hostname)) {
	throw new TypeError("loopback_database_required");
}

const fixture = new GlobalTripFixture();
const requests: HttpProof[] = [];
const requirements: RequirementResult[] = [];
const googleCaptures: GoogleCapture[] = [];
const destinationIds = new Set<string>();
const startedAt = new Date().toISOString();
let activeRequirement = "setup";
let cleanupFailures: number | null = null;
let edgeProcess: Bun.Subprocess<"ignore", "pipe", "pipe"> | null = null;
let googleServer: ReturnType<typeof Bun.serve> | null = null;
let context: RuntimeContext | null = null;
let destinationCleanupBefore: Json = [];
let destinationCleanupAfter: Json = [];
let destinationCleanupFailures = 0;

function json(value: unknown): Json {
	return jsonSchema.parse(JSON.parse(JSON.stringify(value)));
}
function message(error: unknown): string {
	return error instanceof Error ? `${error.name}: ${error.message}` : String(error);
}
function check(condition: unknown, assertion: string): asserts condition {
	if (!condition) throw new TypeError(`assertion_failed:${assertion}`);
	const result = requirements.at(-1);
	if (result?.id === activeRequirement) result.assertions.push(assertion);
}
function object(value: unknown): Record<string, Json> {
	const parsed = jsonObjectSchema.safeParse(value);
	check(parsed.success, "response body is a JSON object");
	return parsed.data;
}
function array(value: unknown): Json[] {
	const parsed = jsonArraySchema.safeParse(value);
	check(parsed.success, "response body is a JSON array");
	return parsed.data;
}
function field<T>(row: Record<string, Json>, key: string, schema: z.ZodType<T>): T {
	return schema.parse(row[key]);
}
function uuid(value: unknown, label: string): string {
	check(typeof value === "string" && UUID.test(value), `${label} is a UUID`);
	return value;
}
function firstRow(value: unknown): Record<string, Json> {
	if (Array.isArray(value)) {
		check(value.length === 1, "response has exactly one row");
		return object(value[0]);
	}
	return object(value);
}

async function token(actor: GlobalTripActor): Promise<string> {
	const session = await actor.client.auth.getSession();
	const value = session.data.session?.access_token;
	if (!value) throw new TypeError("fixture_access_token_missing");
	return value;
}

async function http(input: {
	name: string;
	path?: string;
	authPath?: string;
	absoluteUrl?: string;
	method?: string;
	payload?: unknown;
	token?: string | null;
	admin?: boolean;
	prefer?: string;
}): Promise<HttpProof> {
	const method = input.method ?? (input.payload === undefined ? "GET" : "POST");
	const url = input.absoluteUrl ?? new URL(input.authPath === undefined ? `/rest/v1/${input.path ?? ""}` : `/auth/v1/${input.authPath}`, status.apiUrl).href;
	const authToken = input.admin ? status.serviceRoleKey : input.token;
	const localApiRequest = input.absoluteUrl === undefined || input.authPath !== undefined;
	const response = await fetch(url, {
		method,
		headers: {
			...(localApiRequest ? { apikey: input.admin ? status.serviceRoleKey : status.anonKey } : {}),
			...(authToken ? { Authorization: `Bearer ${authToken}` } : {}),
			"Content-Type": "application/json",
			...(input.prefer ? { Prefer: input.prefer } : {}),
		},
		...(input.payload === undefined ? {} : { body: JSON.stringify(input.payload) }),
		signal: AbortSignal.timeout(30_000),
	});
	const raw = await response.text();
	let body: Json = null;
	if (raw.length > 0) {
		try { body = jsonSchema.parse(JSON.parse(raw)); } catch { body = raw; }
	}
	const proof: HttpProof = {
		requirement: activeRequirement,
		name: input.name,
		method,
		url,
		payload: json(input.payload ?? null),
		status: response.status,
		body,
	};
	requests.push(proof);
	return proof;
}
function expectStatus(proof: HttpProof, expected: number | readonly number[]): void {
	const statuses = Array.isArray(expected) ? expected : [expected];
	check(statuses.includes(proof.status), `${proof.name} HTTP status is ${statuses.join(" or ")}, got ${proof.status}`);
}
function expectStructured4xx(proof: HttpProof): void {
	check(proof.status >= 400 && proof.status < 500, `${proof.name} returns a 4xx rejection, got ${proof.status}`);
	const rejection = object(proof.body);
	check(
		["error", "message", "code"].some((key) => typeof rejection[key] === "string" && rejection[key].length > 0),
		`${proof.name} returns a structured rejection body`,
	);
}
function rememberDestination(value: unknown, label: string): string {
	const id = uuid(value, label);
	destinationIds.add(id);
	return id;
}
async function rpc(name: string, fn: string, payload: unknown, actorToken: string, expected = 200): Promise<Json> {
	const proof = await http({ name, path: `rpc/${fn}`, payload, token: actorToken });
	expectStatus(proof, expected);
	return proof.body;
}
async function adminRpc(name: string, fn: string, payload: unknown): Promise<Json> {
	const proof = await http({ name, path: `rpc/${fn}`, payload, admin: true });
	expectStatus(proof, 200);
	return proof.body;
}
async function adminGet(name: string, path: string): Promise<Json> {
	const proof = await http({ name, path, admin: true });
	expectStatus(proof, 200);
	return proof.body;
}
async function actorGet(name: string, path: string, actorToken: string | null): Promise<HttpProof> {
	return http({ name, path, token: actorToken });
}
async function insert(name: string, table: string, payload: unknown, actorToken: string, admin = false): Promise<Json> {
	const proof = await http({ name, path: table, payload, token: actorToken, admin, prefer: "return=representation" });
	expectStatus(proof, 201);
	return proof.body;
}
async function snapshotTripStops(ctx: RuntimeContext, name: string): Promise<Json> {
	return adminGet(name, `trip_stops?trip_id=eq.${ctx.ready.trip.id}&select=id,trip_id,destination_id,position,local_start_date,local_end_date,timezone,visit_kind&order=position.asc,id.asc`);
}
async function requirement(id: string, title: string, action: () => Promise<void>): Promise<void> {
	activeRequirement = id;
	const result: RequirementResult = { id, title, status: "fail", assertions: [] };
	requirements.push(result);
	try {
		await action();
		result.status = "pass";
	} catch (error) {
		result.error = message(error);
	}
}

async function loadCity(ctx: RuntimeContext, key: string, country: string, sourceId: string): Promise<void> {
	const proof = await actorGet(
		`catalog-${key}`,
		`city_catalog?source=eq.geonames&source_city_id=eq.${sourceId}&country_iso2=eq.${country}&select=city_id,country_iso2,name,latitude,longitude,timezone`,
		ctx.tokens.owner,
	);
	expectStatus(proof, 200);
	const row = firstRow(proof.body);
	ctx.cities[key] = cityResponseSchema.parse(row);
}
async function confirmCatalog(ctx: RuntimeContext, key: string, actor: keyof RuntimeContext["tokens"] = "owner", tripId = ctx.ready.trip.id): Promise<string> {
	const city = ctx.cities[key];
	const value = await rpc(`confirm-${key}-${actor}`, "confirm_destination_identity", {
		p_trip_id: tripId, p_city_id: city.city_id, p_country_iso2: city.country_iso2,
		p_provider_place_id: null, p_raw_label: null, p_manual_timezone: null,
		p_resolution_source: "catalog",
	}, ctx.tokens[actor]);
	return rememberDestination(value, `${key} destination`);
}
function stopPayload(tripId: string, destinationId: string, position: number, start: string | null, end: string | null, timezone: string | null, kind = "visit") {
	return { p_stop_id: null, p_trip_id: tripId, p_destination_id: destinationId, p_position: position,
		p_local_start_date: start, p_local_end_date: end, p_timezone: timezone, p_visit_kind: kind };
}
async function createStop(ctx: RuntimeContext, key: string, destinationId: string, position: number, start: string | null, end: string | null, timezone: string | null, kind = "visit", actor: keyof RuntimeContext["tokens"] = "owner", tripId = ctx.ready.trip.id): Promise<string> {
	const body = await rpc(`stop-${key}`, "upsert_trip_stop", stopPayload(tripId, destinationId, position, start, end, timezone, kind), ctx.tokens[actor]);
	const id = uuid(firstRow(body).id, `${key} stop`);
	ctx.stops[key] = id;
	return id;
}
function scheduleContext(scheduleId: string, tripId: string, fields: Record<string, unknown>) {
	return { p_schedule_id: scheduleId, p_trip_id: tripId, p_stop_id: null, p_departure_stop_id: null,
		p_arrival_stop_id: null, p_local_start_date: null, p_local_start_time: null, p_timezone: null,
		p_start_at: null, p_local_end_date: null, p_local_end_time: null, p_end_timezone: null,
		p_end_at: null, p_status: "confirmed", ...fields };
}

async function verifyC1(ctx: RuntimeContext): Promise<void> {
	const catalogBefore = await adminGet("catalog-version-before", "catalog_versions?is_current=eq.true&select=source,version,manifest_sha256,country_count,city_count,alias_count&order=source.asc");
	await Promise.all([
		loadCity(ctx, "zurich", "CH", "2657896"), loadCity(ctx, "milano", "IT", "3173435"),
		loadCity(ctx, "london", "GB", "2643743"), loadCity(ctx, "newYork", "US", "5128581"),
		loadCity(ctx, "lima", "PE", "3936456"),
	]);
	const repeatCatalog = await actorGet("catalog-zurich-stable-repeat", `city_catalog?source_city_id=eq.2657896&select=city_id`, ctx.tokens.owner);
	expectStatus(repeatCatalog, 200);
	check(firstRow(repeatCatalog.body).city_id === ctx.cities.zurich.city_id, "catalog city ID is stable across HTTP reads");
	for (const key of ["zurich", "milano", "london", "newYork", "lima"]) ctx.destinations[key] = await confirmCatalog(ctx, key);
	const destinationCountBeforeProviderReuse = destinationIds.size;
	const providerPlaceId = `global-trip-verifier:${ctx.ready.runId}:shared-provider`;
	const providerPayload = {
		p_city_id: null, p_country_iso2: "CH", p_provider_place_id: providerPlaceId,
		p_raw_label: "Zurich HB", p_manual_timezone: "Europe/Zurich", p_resolution_source: "google_place",
	};
	const firstProviderId = rememberDestination(await rpc("provider-identity-first-owner", "confirm_destination_identity", {
		...providerPayload, p_trip_id: ctx.ready.trip.id,
	}, ctx.tokens.owner), "first provider destination");
	const reusedProviderId = rememberDestination(await rpc("provider-identity-second-owner", "confirm_destination_identity", {
		...providerPayload, p_trip_id: ctx.ready.outsiderTrip.id,
	}, ctx.tokens.outsider), "reused provider destination");
	const providerRows = array(await adminGet("provider-identity-shared-row", `destination_identities?provider_place_id=eq.${encodeURIComponent(providerPlaceId)}&select=id,provider_place_id,confirmed_by`)).map(object);
	check(firstProviderId === reusedProviderId, "two trip owners receive the same UUID for one provider identity");
	check(providerRows.length === 1 && field(providerRows[0], "id", z.string().uuid()) === firstProviderId, "one global provider identity row backs both confirmations");
	check(destinationIds.size === destinationCountBeforeProviderReuse + 1, "reused provider UUID is deduplicated in the exact destination cleanup set");
	ctx.destinations.countryOnly = rememberDestination(await rpc("confirm-country-only", "confirm_destination_identity", {
		p_trip_id: ctx.ready.trip.id, p_city_id: null, p_country_iso2: "PE", p_provider_place_id: null,
		p_raw_label: null, p_manual_timezone: null, p_resolution_source: "manual",
	}, ctx.tokens.owner), "country-only destination");
	const countryIdentity = firstRow(await adminGet("country-only-destination-state", `destination_identities?id=eq.${ctx.destinations.countryOnly}&select=id,scope,country_iso2,city_id,city_name,latitude,longitude,timezone,raw_label`));
	check(countryIdentity.scope === "country" && countryIdentity.country_iso2 === "PE" && countryIdentity.city_id === null && countryIdentity.timezone === null, "country-only identity has no city, coordinates, or timezone");
	await createStop(ctx, "zurich-first", ctx.destinations.zurich, 0, "2026-09-01", "2026-09-05", "Europe/Zurich");
	await createStop(ctx, "milano-overlap", ctx.destinations.milano, 1, "2026-09-04", "2026-09-07", "Europe/Rome", "visit", "editor");
	await createStop(ctx, "london-unknown", ctx.destinations.london, 2, null, null, null);
	await createStop(ctx, "new-york", ctx.destinations.newYork, 3, "2026-09-10", "2026-09-11", "America/New_York");
	await createStop(ctx, "lima", ctx.destinations.lima, 4, "2026-09-12", "2026-09-13", "America/Lima");
	await createStop(ctx, "zurich-repeat", ctx.destinations.zurich, 5, "2026-09-03", "2026-09-06", "Europe/Zurich");
	await createStop(ctx, "country-only", ctx.destinations.countryOnly, 6, null, null, null);
	const stops = array(await snapshotTripStops(ctx, "stops-valid-state")).map(object);
	check(stops.length === 7, "seven ordered stops span CH, IT, GB, US, and PE including a country-only stop");
	check(field(stops[0], "destination_id", z.string()) === field(stops[5], "destination_id", z.string()), "repeated Zurich stops retain one destination identity");
	check(field(stops[1], "local_start_date", z.string()) === "2026-09-04" && field(stops[0], "local_end_date", z.string()) === "2026-09-05", "overlapping local stop dates persist");
	check(field(stops[2], "local_start_date", z.null()) === null && field(stops[2], "timezone", z.null()) === null, "unknown stop dates do not invent timezone or midnight");
	check(field(stops[6], "destination_id", z.string().uuid()) === ctx.destinations.countryOnly && field(stops[6], "timezone", z.null()) === null, "country-only stop persists without invented city or timezone");

	const movementId = crypto.randomUUID();
	await insert("movement-schedule-shell", "schedules", { id: movementId, trip_id: ctx.ready.trip.id,
		title: `${ctx.ready.runId}-movement`, start_at: "2026-09-10T14:00:00Z", end_at: "2026-09-10T16:00:00Z",
		status: "confirmed", created_by: ctx.ready.owner.id }, ctx.tokens.owner);
	const movement = firstRow(await rpc("movement-context", "upsert_schedule_context", scheduleContext(movementId, ctx.ready.trip.id, {
		p_departure_stop_id: ctx.stops["new-york"], p_arrival_stop_id: ctx.stops.lima,
		p_local_start_date: "2026-09-10", p_local_start_time: "10:00:00", p_timezone: "America/New_York", p_start_at: "2026-09-10T14:00:00Z",
		p_local_end_date: "2026-09-10", p_local_end_time: "11:00:00", p_end_timezone: "America/Lima", p_end_at: "2026-09-10T16:00:00Z",
	}), ctx.tokens.owner));
	ctx.schedules.movement = movementId;
	check(movement.id === movementId && movement.departure_stop_id === ctx.stops["new-york"] && movement.arrival_stop_id === ctx.stops.lima, "one movement schedule links two distinct stops under one ID");
	const movementRead = array(await adminGet("movement-counted-once", `schedules?id=eq.${movementId}&select=id,departure_stop_id,arrival_stop_id`));
	check(movementRead.length === 1, "movement persists exactly once");

	const wishlistId = crypto.randomUUID();
	await insert("wishlist-create", "schedules", { id: wishlistId, trip_id: ctx.ready.trip.id, title: `${ctx.ready.runId}-wishlist`,
		description: "preserve-this", start_at: null, end_at: null, status: "wishlist", created_by: ctx.ready.owner.id }, ctx.tokens.owner);
	await insert("wishlist-owner-vote", "schedule_votes",
		{ trip_id: ctx.ready.trip.id, schedule_id: wishlistId, user_id: ctx.ready.owner.id, vote: true }, ctx.tokens.owner);
	await insert("wishlist-viewer-vote", "schedule_votes",
		{ trip_id: ctx.ready.trip.id, schedule_id: wishlistId, user_id: ctx.ready.viewer.id, vote: false }, ctx.tokens.viewer);
	const confirmed = firstRow(await rpc("wishlist-confirm-same-id", "upsert_schedule_context", scheduleContext(wishlistId, ctx.ready.trip.id, {
		p_stop_id: ctx.stops["london-unknown"], p_local_start_date: "2026-09-16", p_local_start_time: "09:00:00",
		p_timezone: "Europe/London", p_start_at: "2026-09-16T08:00:00Z", p_local_end_date: "2026-09-16",
		p_local_end_time: "10:00:00", p_end_timezone: "Europe/London", p_end_at: "2026-09-16T09:00:00Z",
	}), ctx.tokens.editor));
	ctx.schedules.wishlist = wishlistId;
	const votes = array(await adminGet("wishlist-preserved-votes", `schedule_votes?schedule_id=eq.${wishlistId}&select=user_id,vote&order=user_id.asc`));
	check(confirmed.id === wishlistId && confirmed.description === "preserve-this" && votes.length === 2, "wishlist confirmation preserves ID, memo, and votes");

	const foreignDestination = rememberDestination(await rpc("foreign-destination", "confirm_destination_identity", {
		p_trip_id: ctx.ready.outsiderTrip.id, p_city_id: null, p_country_iso2: "IT", p_provider_place_id: null,
		p_raw_label: "Foreign Milano", p_manual_timezone: "Europe/Rome", p_resolution_source: "manual",
	}, ctx.tokens.outsider), "foreign destination");
	const foreignStop = await createStop(ctx, "foreign", foreignDestination, 0, "2026-09-20", "2026-09-21", "Europe/Rome", "visit", "outsider", ctx.ready.outsiderTrip.id);
	const before = json({
		main: await snapshotTripStops(ctx, "failure-state-before-main"),
		foreign: await adminGet("failure-state-before-foreign", `trip_stops?trip_id=eq.${ctx.ready.outsiderTrip.id}&select=id,trip_id,destination_id,position,local_start_date,local_end_date,timezone,visit_kind&order=position.asc,id.asc`),
	});
	const malformed = await http({ name: "malformed-partial-stop", path: "rpc/upsert_trip_stop", payload: stopPayload(ctx.ready.trip.id, ctx.destinations.zurich, 6, "2026-09-20", null, "Europe/Zurich"), token: ctx.tokens.owner });
	const crossTrip = await http({ name: "cross-trip-stop-update", path: "rpc/upsert_trip_stop", payload: { ...stopPayload(ctx.ready.trip.id, ctx.destinations.zurich, 6, null, null, null), p_stop_id: foreignStop }, token: ctx.tokens.owner });
	const outsider = await http({ name: "outsider-stop-write", path: "rpc/upsert_trip_stop", payload: stopPayload(ctx.ready.trip.id, ctx.destinations.zurich, 6, null, null, null), token: ctx.tokens.outsider });
	for (const proof of [malformed, crossTrip, outsider]) expectStructured4xx(proof);
	const after = json({
		main: await snapshotTripStops(ctx, "failure-state-after-main"),
		foreign: await adminGet("failure-state-after-foreign", `trip_stops?trip_id=eq.${ctx.ready.outsiderTrip.id}&select=id,trip_id,destination_id,position,local_start_date,local_end_date,timezone,visit_kind&order=position.asc,id.asc`),
	});
	check(JSON.stringify(after) === JSON.stringify(before), "malformed, cross-trip, and outsider stop failures leave both affected trips unchanged");
	const catalogAfter = await adminGet("catalog-version-after", "catalog_versions?is_current=eq.true&select=source,version,manifest_sha256,country_count,city_count,alias_count&order=source.asc");
	check(JSON.stringify(catalogAfter) === JSON.stringify(catalogBefore), "existing catalog version, checksums, and row counts remain intact");
}

async function verifyC2(ctx: RuntimeContext): Promise<void> {
	const members = array(await adminGet("membership-before-attendance", `trip_members?trip_id=eq.${ctx.ready.trip.id}&status=eq.accepted&select=user_id,role,status,joined_at&order=user_id.asc`));
	const noStopAttendance = array(await adminGet("attendance-not-inferred-stop", `stop_attendance?stop_id=eq.${ctx.stops["zurich-first"]}&select=user_id,status`));
	const noScheduleAttendance = array(await adminGet("attendance-not-inferred-schedule", `schedule_attendance?schedule_id=eq.${ctx.schedules.wishlist}&select=user_id,status`));
	check(members.length === 3 && noStopAttendance.length === 0 && noScheduleAttendance.length === 0, "accepted membership and joined_at create no attendance");
	await rpc("owner-stop-attending", "set_my_stop_attendance", { p_stop_id: ctx.stops["zurich-first"], p_status: "attending",
		p_join_local_date: null, p_join_local_time: null, p_leave_local_date: null, p_leave_local_time: null, p_timezone: null }, ctx.tokens.owner);
	await rpc("viewer-schedule-declined", "set_my_schedule_attendance", { p_schedule_id: ctx.schedules.wishlist, p_status: "declined" }, ctx.tokens.viewer);
	const distinct = await Promise.all([
		adminGet("stop-attendance-state", `stop_attendance?stop_id=eq.${ctx.stops["zurich-first"]}&select=user_id,status`),
		adminGet("schedule-attendance-state", `schedule_attendance?schedule_id=eq.${ctx.schedules.wishlist}&select=user_id,status`),
	]);
	check(firstRow(distinct[0]).status === "attending" && firstRow(distinct[1]).status === "declined", "stop and schedule attendance remain distinct from each other and membership");
	const boundary = firstRow(await rpc("same-day-1800-attendance-boundary", "set_my_stop_attendance", {
		p_stop_id: ctx.stops["london-unknown"], p_status: "attending",
		p_join_local_date: "2026-09-16", p_join_local_time: "18:00:00",
		p_leave_local_date: "2026-09-16", p_leave_local_time: "19:00:00", p_timezone: "Europe/London",
	}, ctx.tokens.viewer));
	const eventTime = firstRow(await adminGet("same-day-0900-event-time", `schedules?id=eq.${ctx.schedules.wishlist}&select=id,local_start_date,local_start_time,timezone`));
	check(boundary.join_local_date === "2026-09-16" && boundary.join_local_time === "18:00:00" && boundary.leave_local_time === "19:00:00" && eventTime.local_start_time === "09:00:00", "same-day 18:00 attendance boundary remains distinct from the 09:00 event time");

	const expenseId = uuid(await rpc("financial-participants-create", "create_expense_with_participants", {
		p_trip_id: ctx.ready.trip.id, p_schedule_id: ctx.schedules.wishlist, p_title: `${ctx.ready.runId}-attendance-money`,
		p_total_amount: 100, p_currency: "KRW", p_fx_rate: 1, p_paid_by: ctx.ready.owner.id,
		p_expense_date: "2026-09-16", p_memo: "{}", p_usage_type: "shared",
		p_participants: [
			{ user_id: ctx.ready.owner.id, amount: 40, is_settled: false },
			{ user_id: ctx.ready.viewer.id, amount: 60, is_settled: false },
		],
	}, ctx.tokens.owner), "attendance expense");
	const beforeMoney = await adminGet("financial-participants-before", `expense_participants?expense_id=eq.${expenseId}&select=user_id,amount,is_settled&order=user_id.asc`);
	await rpc("viewer-stop-planned", "set_my_stop_attendance", { p_stop_id: ctx.stops["zurich-first"], p_status: "planned",
		p_join_local_date: null, p_join_local_time: null, p_leave_local_date: null, p_leave_local_time: null, p_timezone: null }, ctx.tokens.viewer);
	await rpc("viewer-schedule-attending", "set_my_schedule_attendance", { p_schedule_id: ctx.schedules.wishlist, p_status: "attending" }, ctx.tokens.viewer);
	const afterMoney = await adminGet("financial-participants-after", `expense_participants?expense_id=eq.${expenseId}&select=user_id,amount,is_settled&order=user_id.asc`);
	check(JSON.stringify(afterMoney) === JSON.stringify(beforeMoney), "attendance changes do not mutate financial participants");
	const beforeForgery = await adminGet("self-only-before", `stop_attendance?stop_id=eq.${ctx.stops["zurich-first"]}&user_id=eq.${ctx.ready.viewer.id}&select=user_id,status`);
	const forgery = await http({ name: "owner-cannot-attest-for-viewer", path: `stop_attendance?stop_id=eq.${ctx.stops["zurich-first"]}&user_id=eq.${ctx.ready.viewer.id}`, method: "PATCH", payload: { status: "declined" }, token: ctx.tokens.owner, prefer: "return=representation" });
	expectStatus(forgery, 200);
	check(Array.isArray(forgery.body) && forgery.body.length === 0, "owner cannot update another member attendance");
	const afterForgery = await adminGet("self-only-after", `stop_attendance?stop_id=eq.${ctx.stops["zurich-first"]}&user_id=eq.${ctx.ready.viewer.id}&select=user_id,status`);
	check(JSON.stringify(afterForgery) === JSON.stringify(beforeForgery), "self-only attendance denial leaves state unchanged");
}

async function createCurrencyTrip(ctx: RuntimeContext): Promise<string> {
	const id = crypto.randomUUID();
	await fixture.trackTrip(id);
	await insert("currency-trip-create", "trips", { id, title: `${ctx.ready.runId}-currency`, start_date: "2026-09-01", end_date: "2026-09-30", base_currency: "KRW", created_by: ctx.ready.owner.id }, ctx.tokens.owner, true);
	await insert("currency-trip-members", "trip_members", [
		{ trip_id: id, user_id: ctx.ready.owner.id, role: "owner", status: "accepted", joined_at: new Date().toISOString() },
		{ trip_id: id, user_id: ctx.ready.editor.id, role: "editor", status: "accepted", joined_at: new Date().toISOString() },
		{ trip_id: id, user_id: ctx.ready.viewer.id, role: "viewer", status: "accepted", joined_at: new Date().toISOString() },
	], ctx.tokens.owner, true);
	return id;
}
function expenseV2(ctx: RuntimeContext, tripId: string, title: string, currency: string, base: number, rate: number | null, participants: string[], shares: number[], key = crypto.randomUUID()) {
	return { p_trip_id: tripId, p_schedule_id: null, p_place_id: null, p_title: title,
		p_original_amount_minor: 10_000, p_original_currency: currency, p_base_amount_minor: base,
		p_fx_to_base: rate, p_fx_kind: "reference", p_provider: "verifier-fixed-reference",
		p_quoted_at: "2026-08-31T12:00:00.000Z", p_rate_date: "2026-08-31", p_fetched_at: "2026-08-31T12:00:01.000Z",
		p_paid_by: ctx.ready.owner.id, p_expense_date: "2026-09-01", p_memo: "{}", p_usage_type: "shared",
		p_participant_ids: participants, p_participant_amounts_minor: shares, p_idempotency_key: key };
}
function sameCurrencyExpenseV2(ctx: RuntimeContext, tripId: string, title: string, amount: number, participants: string[], shares: number[]) {
	return {
		...expenseV2(ctx, tripId, title, "KRW", amount, 1, participants, shares),
		p_original_amount_minor: amount, p_fx_kind: "same_currency", p_provider: null,
		p_quoted_at: null, p_rate_date: null, p_fetched_at: null,
	};
}
async function currencyState(tripId: string, name: string): Promise<Json> {
	const expenses = array(await adminGet(`${name}-expenses`, `expenses?trip_id=eq.${tripId}&select=id,title,total_amount,currency,fx_rate,amount_base,paid_by,created_by,usage_type,visibility,memo&order=id.asc`)).map(object);
	const ids = expenses.map((row) => field(row, "id", z.string().uuid()));
	const ledgers = ids.length ? await adminGet(`${name}-ledgers`, `expense_currency_ledger?expense_id=in.(${ids.join(",")})&select=*&order=expense_id.asc`) : [];
	const participants = ids.length ? array(await adminGet(`${name}-participants`, `expense_participants?expense_id=in.(${ids.join(",")})&select=id,expense_id,user_id,amount&order=id.asc`)).map(object) : [];
	const pids = participants.map((row) => field(row, "id", z.string().uuid()));
	const minors = pids.length ? await adminGet(`${name}-minors`, `expense_participant_minor?expense_participant_id=in.(${pids.join(",")})&select=*&order=expense_participant_id.asc`) : [];
	return json({ expenses, ledgers, participants, minors });
}

async function finalizeDraftWithControlledOverlap(
	ctx: RuntimeContext,
	tripId: string,
	payload: Record<string, unknown>,
): Promise<readonly [HttpProof, HttpProof]> {
	const observer = await EventDrivenLockObserver.open([
		"public.finalize_expense_currency_draft(uuid,bigint,numeric,text,text,timestamptz,date,timestamptz,bigint[])",
	]);
	let blocker: LocalSqlSession | undefined;
	try {
		blocker = await LocalSqlSession.open();
		const lockSignal = `GLOBAL_TRIP_FINALIZE_BLOCKER_${crypto.randomUUID().replaceAll("-", "_")}`;
		const lockReady = blocker.waitFor(new RegExp(`^${lockSignal}$`, "m"));
		await blocker.send(`begin; select id from public.trips where id='${tripId}' for update; \\echo ${lockSignal}`);
		await lockReady;
		const bothWaiting = observer.waitForFunctionLockWaits({
			functionName: "finalize_expense_currency_draft",
			minimumDistinctPids: 2,
		}, 30_000);
		const calls = [
			http({ name: "currency-finalize-overlap-1", path: "rpc/finalize_expense_currency_draft", payload, token: ctx.tokens.owner }),
			http({ name: "currency-finalize-overlap-2", path: "rpc/finalize_expense_currency_draft", payload, token: ctx.tokens.owner }),
		] as const;
		const waits = await withTimeout(bothWaiting, 30_000, "finalize_database_lock_wait_timeout");
		check(new Set(waits.map((event) => event.backendPid)).size >= 2, "two distinct PostgreSQL finalization transactions emit function-correlated lock-wait events before blocker release");
		await blocker.close(true);
		return await withTimeout(Promise.all(calls), 30_000, "finalize_overlap_response_timeout");
	} finally {
		await blocker?.close(true);
		await observer.close();
	}
}

async function verifyC3(ctx: RuntimeContext): Promise<void> {
	const tripId = await createCurrencyTrip(ctx);
	const participantIds = [ctx.ready.owner.id, ctx.ready.editor.id, ctx.ready.viewer.id].sort();
	const cases = [
		{ currency: "CHF", base: 160_000, rate: 1_600, shares: [53_334, 53_333, 53_333] },
		{ currency: "EUR", base: 150_000, rate: 1_500, shares: [50_000, 50_000, 50_000] },
		{ currency: "GBP", base: 180_000, rate: 1_800, shares: [60_000, 60_000, 60_000] },
	];
	const expenseIds: string[] = [];
	for (const item of cases) {
		expenseIds.push(uuid(await rpc(`currency-create-${item.currency}`, "create_expense_v2",
			expenseV2(ctx, tripId, `100-${item.currency}`, item.currency, item.base, item.rate, participantIds, item.shares), ctx.tokens.editor), `${item.currency} expense`));
	}
	const summary = firstRow(await rpc("currency-summary-exact", "trip_currency_summary", { p_trip_id: tripId }, ctx.tokens.owner));
	check(summary.base_currency === "KRW" && summary.confirmed_total_minor === 490_000 && summary.draft_count === 0 && summary.is_complete === true, "100 CHF*1600 + 100 EUR*1500 + 100 GBP*1800 equals exactly 490000 KRW minor");
	const participantRows = array(await adminGet("currency-participant-map", `expense_participants?expense_id=in.(${expenseIds.join(",")})&select=id,user_id`)).map(object);
	const participantRowIds = participantRows.map((row) => field(row, "id", z.string().uuid()));
	const minorRows = array(await adminGet("currency-minor-shares", `expense_participant_minor?expense_participant_id=in.(${participantRowIds.join(",")})&select=expense_participant_id,amount_minor`)).map(object);
	const userByPid = new Map(participantRows.map((row) => [field(row, "id", z.string().uuid()), field(row, "user_id", z.string().uuid())]));
	const totals = new Map(participantIds.map((id) => [id, 0]));
	for (const row of minorRows) {
		const participantId = field(row, "expense_participant_id", z.string().uuid());
		const userId = userByPid.get(participantId);
		check(userId !== undefined, "minor row resolves to a validated participant user");
		totals.set(userId, (totals.get(userId) ?? 0) + field(row, "amount_minor", z.number().int()));
	}
	check(JSON.stringify(participantIds.map((id) => totals.get(id))) === JSON.stringify([163_334, 163_333, 163_333]), "summed participant shares are 163334/163333/163333 by sorted UUID");

	const beforeDenied = await currencyState(tripId, "fx-denials-before");
	const missingPayload = { ...expenseV2(ctx, tripId, "missing-fx-denied", "CHF", 0, null, [ctx.ready.owner.id], [0]), p_base_amount_minor: null };
	const zeroPayload = expenseV2(ctx, tripId, "zero-fx-denied", "CHF", 0, 0, [ctx.ready.owner.id], [0]);
	const malformedPayload = { ...expenseV2(ctx, tripId, "missing-provider-denied", "CHF", 160_000, 1600, [ctx.ready.owner.id], [160_000]), p_provider: null };
	const denied = await Promise.all([
		http({ name: "currency-missing-fx-denied", path: "rpc/create_expense_v2", payload: missingPayload, token: ctx.tokens.owner }),
		http({ name: "currency-zero-fx-denied", path: "rpc/create_expense_v2", payload: zeroPayload, token: ctx.tokens.owner }),
		http({ name: "currency-malformed-provenance-denied", path: "rpc/create_expense_v2", payload: malformedPayload, token: ctx.tokens.owner }),
		http({ name: "currency-outsider-denied", path: "rpc/create_expense_v2", payload: expenseV2(ctx, tripId, "outsider-denied", "CHF", 160_000, 1600, [ctx.ready.owner.id], [160_000]), token: ctx.tokens.outsider }),
	]);
	for (const proof of denied) expectStructured4xx(proof);
	check(true, "missing, zero, malformed provenance, and outsider currency writes return structured 4xx rejections");
	const afterDenied = await currencyState(tripId, "fx-denials-after");
	check(JSON.stringify(afterDenied) === JSON.stringify(beforeDenied), "all rejected currency writes leave complete financial state unchanged");

	const parityId = uuid(await rpc("currency-foreign-rate-one", "create_expense_v2", expenseV2(ctx, tripId, "foreign-rate-one", "EUR", 100, 1, [ctx.ready.owner.id], [100]), ctx.tokens.owner), "parity expense");
	const parity = firstRow(await adminGet("currency-rate-one-ledger", `expense_currency_ledger?expense_id=eq.${parityId}&select=fx_to_base,fx_kind,provider,base_amount_minor`));
	check(parity.fx_to_base === 1 && parity.fx_kind === "reference" && parity.base_amount_minor === 100, "foreign reference rate 1 is valid with explicit provenance");

	const originalBefore = array(await adminGet("conversion-originals-before", `expense_currency_ledger?expense_id=in.(${expenseIds.concat(parityId).join(",")})&select=expense_id,original_amount_minor,original_currency&order=expense_id.asc`));
	const rates = {
		CHF: { fx_to_new_base: 0.5, fx_kind: "reference", provider: "reviewed-reference-provider", quoted_at: "2026-08-31T12:00:00.000Z", rate_date: "2026-08-31", fetched_at: "2026-08-31T12:00:01.000Z" },
		EUR: { fx_to_new_base: 0.6, fx_kind: "reference", provider: "reviewed-reference-provider", quoted_at: "2026-08-31T12:00:00.000Z", rate_date: "2026-08-31", fetched_at: "2026-08-31T12:00:01.000Z" },
		GBP: { fx_to_new_base: 0.7, fx_kind: "reference", provider: "reviewed-reference-provider", quoted_at: "2026-08-31T12:00:00.000Z", rate_date: "2026-08-31", fetched_at: "2026-08-31T12:00:01.000Z" },
	};
	const reviewId = uuid(await rpc("conversion-preview", "preview_trip_base_currency_change", { p_trip_id: tripId, p_new_base_currency: "USD", p_rates: rates }, ctx.tokens.owner), "conversion review");
	const review = firstRow(await actorGet("conversion-review-values", `base_currency_change_reviews?id=eq.${reviewId}&select=id,old_base_currency,new_base_currency,status`, ctx.tokens.owner).then((proof) => { expectStatus(proof, 200); return proof.body; }));
	check(review.status === "pending" && review.old_base_currency === "KRW" && review.new_base_currency === "USD", "base currency conversion requires an explicit pending review");
	const applied = await rpc("conversion-apply", "apply_trip_base_currency_change", { p_review_id: reviewId }, ctx.tokens.owner);
	const retried = await rpc("conversion-apply-idempotent", "apply_trip_base_currency_change", { p_review_id: reviewId }, ctx.tokens.owner);
	check(applied === true && retried === true, "reviewed conversion applies atomically and repeated apply is idempotent");
	const originalAfter = array(await adminGet("conversion-originals-after", `expense_currency_ledger?expense_id=in.(${expenseIds.concat(parityId).join(",")})&select=expense_id,original_amount_minor,original_currency&order=expense_id.asc`));
	check(JSON.stringify(originalAfter) === JSON.stringify(originalBefore), "reviewed conversion leaves every original amount and currency unchanged");
	const convertedTrip = firstRow(await adminGet("conversion-trip-after", `trips?id=eq.${tripId}&select=base_currency`));
	check(convertedTrip.base_currency === "USD", "reviewed conversion updates the trip base currency");
	const convertedIds = [...expenseIds, parityId];
	const expectedConversions = new Map([
		[expenseIds[0], { currency: "CHF", ledgerMinor: 5_000, amountBase: 50, shares: [1_667, 1_667, 1_666] }],
		[expenseIds[1], { currency: "EUR", ledgerMinor: 6_000, amountBase: 60, shares: [2_000, 2_000, 2_000] }],
		[expenseIds[2], { currency: "GBP", ledgerMinor: 7_000, amountBase: 70, shares: [2_334, 2_333, 2_333] }],
		[parityId, { currency: "EUR", ledgerMinor: 6_000, amountBase: 60, shares: [6_000] }],
	]);
	const convertedLedgers = array(await adminGet("conversion-ledgers-exact", `expense_currency_ledger?expense_id=in.(${convertedIds.join(",")})&select=expense_id,original_currency,original_amount_minor,base_amount_minor,base_currency,fx_to_base&order=expense_id.asc`)).map(object);
	const convertedExpenses = array(await adminGet("conversion-compatibility-base-exact", `expenses?id=in.(${convertedIds.join(",")})&select=id,total_amount,currency,amount_base&order=id.asc`)).map(object);
	const convertedParticipants = array(await adminGet("conversion-participants-exact", `expense_participants?expense_id=in.(${convertedIds.join(",")})&select=id,expense_id,user_id,amount&order=expense_id.asc,user_id.asc`)).map(object);
	const convertedMinors = array(await adminGet("conversion-participant-minors-exact", `expense_participant_minor?expense_participant_id=in.(${convertedParticipants.map((row) => field(row, "id", z.string().uuid())).join(",")})&select=expense_participant_id,amount_minor`)).map(object);
	const minorByParticipant = new Map(convertedMinors.map((row) => [field(row, "expense_participant_id", z.string().uuid()), field(row, "amount_minor", z.number().int())]));
	for (const expenseId of convertedIds) {
		const expected = expectedConversions.get(expenseId);
		check(expected !== undefined, `conversion expectation exists for ${expenseId}`);
		const ledger = convertedLedgers.find((row) => field(row, "expense_id", z.string().uuid()) === expenseId);
		const expense = convertedExpenses.find((row) => field(row, "id", z.string().uuid()) === expenseId);
		check(ledger !== undefined && expense !== undefined, `${expected.currency} converted ledger and compatibility expense exist`);
		check(field(ledger, "original_amount_minor", z.number().int()) === 10_000 && field(ledger, "original_currency", z.string()) === expected.currency, `${expected.currency} immutable original remains exactly 100 major units`);
		check(field(ledger, "base_amount_minor", z.number().int()) === expected.ledgerMinor && field(ledger, "base_currency", z.string()) === "USD", `${expected.currency} converted ledger is exactly ${expected.ledgerMinor} USD minor`);
		check(field(expense, "amount_base", z.number()) === expected.amountBase && field(expense, "total_amount", z.number()) === 100 && field(expense, "currency", z.string()) === expected.currency, `${expected.currency} compatibility base amount is exactly ${expected.amountBase} USD while original stays 100`);
		const actualShares = convertedParticipants
			.filter((row) => field(row, "expense_id", z.string().uuid()) === expenseId)
			.sort((left, right) => field(left, "user_id", z.string()).localeCompare(field(right, "user_id", z.string())))
			.map((row) => z.number().int().parse(minorByParticipant.get(field(row, "id", z.string().uuid()))));
		check(JSON.stringify(actualShares) === JSON.stringify(expected.shares), `${expected.currency} converted participant minors are exactly ${expected.shares.join("/")}`);
		check(actualShares.reduce((sum, amount) => sum + amount, 0) === expected.ledgerMinor, `${expected.currency} converted participant split sums exactly to its ledger base minor`);
	}
	const convertedSummary = firstRow(await rpc("conversion-summary-exact", "trip_currency_summary", { p_trip_id: tripId }, ctx.tokens.owner));
	check(convertedSummary.base_currency === "USD" && convertedSummary.confirmed_total_minor === 24_000 && convertedSummary.draft_count === 0 && convertedSummary.is_complete === true, "converted authoritative total is exactly 24000 USD minor and complete");

	const draftId = uuid(await rpc("missing-fx-save-draft", "save_expense_currency_draft", {
		p_trip_id: tripId, p_schedule_id: null, p_place_id: null, p_title: "missing-fx-draft", p_original_amount_minor: 12_345,
		p_original_currency: "CHF", p_paid_by: ctx.ready.owner.id, p_expense_date: "2026-09-01", p_memo: "{}",
		p_usage_type: "shared", p_participant_ids: [ctx.ready.owner.id, ctx.ready.editor.id], p_idempotency_key: crypto.randomUUID(),
	}, ctx.tokens.editor), "currency draft");
	const draftSummary = firstRow(await rpc("missing-fx-incomplete-summary", "trip_currency_summary", { p_trip_id: tripId }, ctx.tokens.owner));
	const draft = firstRow(await adminGet("missing-fx-draft-state", `expense_currency_drafts?id=eq.${draftId}&select=id,total_amount_minor,currency`));
	check(draft.total_amount_minor === 12_345 && draft.currency === "CHF" && draftSummary.draft_count === 1 && draftSummary.is_complete === false, "missing FX exists only as a draft and makes totals incomplete");

	const legacyTripId = await createCurrencyTrip(ctx);
	uuid(await rpc("legacy-summary-confirmed-control", "create_expense_v2",
		sameCurrencyExpenseV2(ctx, legacyTripId, "legacy-summary-confirmed-control", 250, [ctx.ready.owner.id], [250]), ctx.tokens.owner), "legacy control expense");
	const legacyExpenseId = crypto.randomUUID();
	await insert("legacy-summary-expense", "expenses", {
		id: legacyExpenseId, trip_id: legacyTripId, title: `${ctx.ready.runId}-legacy-summary`, total_amount: 123,
		currency: "KRW", fx_rate: 1, paid_by: ctx.ready.owner.id, split_type: "equal", expense_date: "2026-09-01",
		created_by: ctx.ready.owner.id, usage_type: "shared", memo: "{}",
	}, ctx.tokens.owner);
	await insert("legacy-summary-participant", "expense_participants", {
		id: crypto.randomUUID(), expense_id: legacyExpenseId, user_id: ctx.ready.owner.id, amount: 123, is_settled: false,
	}, ctx.tokens.owner);
	const legacySummary = firstRow(await rpc("legacy-summary-incomplete", "trip_currency_summary", { p_trip_id: legacyTripId }, ctx.tokens.owner));
	const legacyStored = firstRow(await adminGet("legacy-summary-stored-values", `expenses?id=eq.${legacyExpenseId}&select=id,total_amount,currency,fx_rate,amount_base`));
	check(legacySummary.confirmed_total_minor === 250 && legacySummary.draft_count === 0 && legacySummary.is_complete === false, "a ledgerless legacy expense makes the isolated summary incomplete while preserving its 250 confirmed minor total");
	check(legacyStored.total_amount === 123 && legacyStored.currency === "KRW" && legacyStored.fx_rate === 1 && legacyStored.amount_base === 123, "legacy compatibility amounts remain stored unchanged");

	const erasureTripId = await createCurrencyTrip(ctx);
	await insert("erasure-summary-subject-membership", "trip_members", {
		trip_id: erasureTripId, user_id: ctx.ready.outsider.id, role: "viewer", status: "accepted", joined_at: new Date().toISOString(),
	}, ctx.tokens.owner, true);
	const erasureExpenseId = uuid(await rpc("erasure-summary-confirmed-expense", "create_expense_v2",
		sameCurrencyExpenseV2(ctx, erasureTripId, "erasure-summary-confirmed", 100,
			[ctx.ready.owner.id, ctx.ready.outsider.id], [50, 50]), ctx.tokens.owner), "erasure summary expense");
	const erasureBefore = firstRow(await rpc("erasure-summary-before", "trip_currency_summary", { p_trip_id: erasureTripId }, ctx.tokens.owner));
	check(erasureBefore.confirmed_total_minor === 100 && erasureBefore.is_complete === true, "isolated erasure summary starts at 100 confirmed minor and complete");
	const unrelatedBefore = json({
		mainTrip: await currencyState(ctx.ready.trip.id, "erasure-unrelated-main-before"),
		currencyTrip: await currencyState(tripId, "erasure-unrelated-currency-before"),
		legacyTrip: await currencyState(legacyTripId, "erasure-unrelated-legacy-before"),
	});
	await adminRpc("erasure-summary-remove-subject", "reconcile_account_erasure_expenses", { p_subject_id: ctx.ready.outsider.id });
	const unrelatedAfter = json({
		mainTrip: await currencyState(ctx.ready.trip.id, "erasure-unrelated-main-after"),
		currencyTrip: await currencyState(tripId, "erasure-unrelated-currency-after"),
		legacyTrip: await currencyState(legacyTripId, "erasure-unrelated-legacy-after"),
	});
	const erasureSummary = firstRow(await rpc("erasure-summary-incomplete", "trip_currency_summary", { p_trip_id: erasureTripId }, ctx.tokens.owner));
	const remainingShares = array(await adminGet("erasure-summary-remaining-shares", `expense_participants?expense_id=eq.${erasureExpenseId}&select=id,user_id`)).map(object);
	const remainingMinor = firstRow(await adminGet("erasure-summary-remaining-minor", `expense_participant_minor?expense_participant_id=eq.${field(remainingShares[0], "id", z.string().uuid())}&select=amount_minor`));
	check(erasureSummary.confirmed_total_minor === 100 && erasureSummary.draft_count === 0 && erasureSummary.is_complete === false, "missing lifecycle share makes the isolated summary incomplete while preserving its 100 confirmed minor total");
	check(remainingShares.length === 1 && field(remainingShares[0], "user_id", z.string().uuid()) === ctx.ready.owner.id && remainingMinor.amount_minor === 50, "erasure removes only the subject share and leaves the owner's 50 minor share");
	check(JSON.stringify(unrelatedAfter) === JSON.stringify(unrelatedBefore), "account erasure leaves every earlier scenario's financial rows byte-for-byte unchanged");

	const overlapTripId = await createCurrencyTrip(ctx);
	const overlapDraftId = uuid(await rpc("currency-finalize-overlap-draft", "save_expense_currency_draft", {
		p_trip_id: overlapTripId, p_schedule_id: null, p_place_id: null, p_title: "controlled-overlap-draft",
		p_original_amount_minor: 100, p_original_currency: "KRW", p_paid_by: ctx.ready.owner.id,
		p_expense_date: "2026-09-01", p_memo: "{}", p_usage_type: "shared",
		p_participant_ids: [ctx.ready.owner.id, ctx.ready.editor.id], p_idempotency_key: crypto.randomUUID(),
	}, ctx.tokens.owner), "controlled overlap draft");
	const finalizationPayload = {
		p_draft_id: overlapDraftId, p_base_amount_minor: 100, p_fx_to_base: 1, p_fx_kind: "same_currency",
		p_provider: null, p_quoted_at: null, p_rate_date: null, p_fetched_at: null,
		p_participant_amounts_minor: [50, 50],
	};
	const finalized = await finalizeDraftWithControlledOverlap(ctx, overlapTripId, finalizationPayload);
	for (const proof of finalized) expectStatus(proof, 200);
	const finalizedIds = finalized.map((proof) => uuid(proof.body, `${proof.name} expense`));
	const finalizedRows = array(await adminGet("currency-finalize-overlap-shared-row", `expenses?trip_id=eq.${overlapTripId}&select=id,trip_id,title`)).map(object);
	check(finalizedIds[0] === finalizedIds[1], "two identical overlapped finalization HTTP calls return one shared expense UUID");
	check(finalizedRows.length === 1 && field(finalizedRows[0], "id", z.string().uuid()) === finalizedIds[0], "controlled overlap persists exactly one finalized expense in its trip");
}

async function visitSummary(ctx: RuntimeContext, name: string, actor: keyof RuntimeContext["tokens"] = "owner"): Promise<Record<string, Json>> {
	return object(await rpc(name, "get_my_visit_summary", {}, ctx.tokens[actor]));
}
async function attendance(ctx: RuntimeContext, stopId: string, state: string, actor: keyof RuntimeContext["tokens"]): Promise<void> {
	await rpc(`attendance-${actor}-${stopId.slice(0, 8)}-${state}`, "set_my_stop_attendance", { p_stop_id: stopId, p_status: state,
		p_join_local_date: null, p_join_local_time: null, p_leave_local_date: null, p_leave_local_time: null, p_timezone: null }, ctx.tokens[actor]);
}
async function verifyC4(ctx: RuntimeContext): Promise<void> {
	const manualKey = crypto.randomUUID();
	const manualPayload = { p_title: "unknown-multi-destination", p_date_precision: "unknown", p_start_date: null, p_end_date: null,
		p_destinations: [
			{ country_iso2: "PE", city_id: ctx.cities.lima.city_id },
			{ country_iso2: "PE", city_id: ctx.cities.lima.city_id },
			{ country_iso2: "CH", raw_label: "Unresolved Alpine stop", timezone: "Europe/Zurich" },
		], p_idempotency_key: manualKey };
	const manualId = uuid(await rpc("manual-unknown-multi-destination", "create_manual_visit", manualPayload, ctx.tokens.owner), "manual visit");
	const manualRetry = uuid(await rpc("manual-idempotent-retry", "create_manual_visit", manualPayload, ctx.tokens.owner), "manual retry");
	check(manualRetry === manualId, "manual visit retry is idempotent");
	const manualSummary = await visitSummary(ctx, "manual-deduplicated-summary");
	const limaRow = array(field(manualSummary, "cities", jsonArraySchema))
		.map((row) => object(row))
		.find((row) => field(row, "cityId", z.string()) === ctx.cities.lima.city_id);
	const limaCount = limaRow === undefined ? undefined : field(limaRow, "visitCount", z.number().int());
	const countryRows = array(field(manualSummary, "countries", jsonArraySchema)).map(object);
	const countryCount = (countryIso2: string) => {
		const row = countryRows.find((candidate) => field(candidate, "countryIso2", z.string()) === countryIso2);
		return row === undefined ? undefined : field(row, "visitCount", z.number().int());
	};
	check(manualSummary.journeyCount === 1 && limaCount === 1, "unknown manual multi-destination journey deduplicates repeated Lima per journey");
	check(countryCount("PE") === 1 && countryCount("CH") === 1, "country counts are deduplicated once per journey alongside the Lima city count");
	const overallId = uuid(await rpc("manual-overall-period", "create_manual_visit", {
		p_title: "overall-trip-period", p_date_precision: "day", p_start_date: "2024-05-01", p_end_date: "2024-05-31",
		p_destinations: [{ country_iso2: "PE" }, { country_iso2: "GB" }], p_idempotency_key: crypto.randomUUID(),
	}, ctx.tokens.owner), "overall-period manual journey");
	const overallJourney = firstRow(await actorGet("manual-overall-period-state", `personal_visit_journeys?id=eq.${overallId}&select=id,date_precision,start_date,end_date`, ctx.tokens.owner).then((proof) => { expectStatus(proof, 200); return proof.body; }));
	check(overallJourney.date_precision === "day" && overallJourney.start_date === "2024-05-01" && overallJourney.end_date === "2024-05-31", "manual journey stores one explicit overall period for all destinations");

	await attendance(ctx, ctx.stops["zurich-first"], "attending", "editor");
	await attendance(ctx, ctx.stops["milano-overlap"], "planned", "editor");
	await attendance(ctx, ctx.stops["london-unknown"], "attending", "editor");
	const transitDestination = rememberDestination(await rpc("visit-transit-destination", "confirm_destination_identity", {
		p_trip_id: ctx.ready.trip.id, p_city_id: null, p_country_iso2: "PE", p_provider_place_id: null,
		p_raw_label: "Lima transit", p_manual_timezone: "America/Lima", p_resolution_source: "manual",
	}, ctx.tokens.editor), "transit destination");
	const transitStop = await createStop(ctx, "visit-transit", transitDestination, 7, "2026-09-18", "2026-09-18", "America/Lima", "transit", "editor");
	await attendance(ctx, transitStop, "attending", "editor");
	const beforeFailures = await adminGet("visit-failures-before", `personal_visit_journeys?owner_id=eq.${ctx.ready.editor.id}&select=id,source_trip_id,idempotency_key&order=id.asc`);
	const plannedFailure = await http({ name: "planned-stop-import-denied", path: "rpc/import_confirmed_trip_visit", payload: { p_trip_id: ctx.ready.trip.id, p_stop_ids: [ctx.stops["milano-overlap"]], p_idempotency_key: crypto.randomUUID() }, token: ctx.tokens.editor });
	const transitFailure = await http({ name: "transit-stop-import-denied", path: "rpc/import_confirmed_trip_visit", payload: { p_trip_id: ctx.ready.trip.id, p_stop_ids: [transitStop], p_idempotency_key: crypto.randomUUID() }, token: ctx.tokens.editor });
	expectStructured4xx(plannedFailure);
	expectStructured4xx(transitFailure);
	check(true, "planned and transit stops are excluded with structured 4xx rejections");
	const afterFailures = await adminGet("visit-failures-after", `personal_visit_journeys?owner_id=eq.${ctx.ready.editor.id}&select=id,source_trip_id,idempotency_key&order=id.asc`);
	check(JSON.stringify(afterFailures) === JSON.stringify(beforeFailures), "planned/transit import failures leave journey state unchanged");
	const importKey = crypto.randomUUID();
	const importedId = uuid(await rpc("attending-visited-import", "import_confirmed_trip_visit", { p_trip_id: ctx.ready.trip.id,
		p_stop_ids: [ctx.stops["zurich-first"], ctx.stops["london-unknown"]], p_idempotency_key: importKey }, ctx.tokens.editor), "imported visit");
	const importedRetry = uuid(await rpc("attending-import-idempotent", "import_confirmed_trip_visit", { p_trip_id: ctx.ready.trip.id,
		p_stop_ids: [ctx.stops["zurich-first"], ctx.stops["london-unknown"]], p_idempotency_key: importKey }, ctx.tokens.editor), "import retry");
	const importedRows = array(await adminGet("attending-import-destinations", `personal_visit_destinations?journey_id=eq.${importedId}&select=source_stop_id,country_iso2,visit_kind&order=source_stop_id.asc`)).map(object);
	check(importedRetry === importedId && importedRows.length === 2 && importedRows.every((row) => field(row, "visit_kind", z.string()) === "visited"), "only explicitly attending selected visit stops import and retry returns one journey");
	const outsiderRead = await actorGet("visit-outsider-private-read", `personal_visit_journeys?id=eq.${manualId}&select=id,title`, ctx.tokens.outsider);
	expectStatus(outsiderRead, 200);
	check(Array.isArray(outsiderRead.body) && outsiderRead.body.length === 0, "outsider cannot read another user's personal journey");

	const sourceDestination = rememberDestination(await rpc("preservation-source-destination", "confirm_destination_identity", {
		p_trip_id: ctx.ready.outsiderTrip.id, p_city_id: null, p_country_iso2: "PE", p_provider_place_id: null,
		p_raw_label: "Preserved Lima", p_manual_timezone: "America/Lima", p_resolution_source: "manual",
	}, ctx.tokens.outsider), "preservation destination");
	const sourceStop = await createStop(ctx, "preservation-source", sourceDestination, 1, "2026-09-22", "2026-09-23", "America/Lima", "visit", "outsider", ctx.ready.outsiderTrip.id);
	await attendance(ctx, sourceStop, "attending", "outsider");
	const preservedJourney = uuid(await rpc("preservation-import", "import_confirmed_trip_visit", { p_trip_id: ctx.ready.outsiderTrip.id, p_stop_ids: [sourceStop], p_idempotency_key: crypto.randomUUID() }, ctx.tokens.outsider), "preserved journey");
	const snapshotBefore = firstRow(await adminGet("preservation-snapshot-before", `personal_visit_destinations?journey_id=eq.${preservedJourney}&select=country_iso2,city_name,timezone`));
	const tripDelete = await http({ name: "preservation-source-trip-delete", path: `trips?id=eq.${ctx.ready.outsiderTrip.id}`, method: "DELETE", admin: true, prefer: "return=representation" });
	expectStatus(tripDelete, 200);
	const journeyAfter = firstRow(await actorGet("preservation-journey-after", `personal_visit_journeys?id=eq.${preservedJourney}&select=id,source_trip_id`, ctx.tokens.outsider).then((proof) => { expectStatus(proof, 200); return proof.body; }));
	const snapshotAfter = firstRow(await actorGet("preservation-snapshot-after", `personal_visit_destinations?journey_id=eq.${preservedJourney}&select=country_iso2,city_name,timezone`, ctx.tokens.outsider).then((proof) => { expectStatus(proof, 200); return proof.body; }));
	check(journeyAfter.source_trip_id === null && JSON.stringify(snapshotAfter) === JSON.stringify(snapshotBefore), "source trip deletion nulls source while preserving immutable destination snapshot");

	const erasedJourney = uuid(await rpc("direct-auth-cascade-smoke-visit-create", "create_manual_visit", { p_title: "direct-auth-cascade-smoke", p_date_precision: "unknown",
		p_start_date: null, p_end_date: null, p_destinations: [{ country_iso2: "PE", raw_label: "Lima" }], p_idempotency_key: crypto.randomUUID() }, ctx.tokens.outsider), "Auth cascade smoke journey");
	const deletion = await http({ name: "direct-auth-cascade-smoke-user-delete", authPath: `admin/users/${ctx.ready.outsider.id}`, method: "DELETE", payload: { should_soft_delete: false }, admin: true });
	expectStatus(deletion, 200);
	check(Object.keys(object(deletion.body)).length === 0, "direct local Auth deletion records its URL, HTTP 200, and parsed empty JSON body");
	const residue = array(await adminGet("direct-auth-cascade-smoke-residue", `personal_visit_journeys?id=eq.${erasedJourney}&select=id`));
	check(residue.length === 0, "direct Auth deletion cascades the personal visit row (smoke only, not the account-erasure workflow)");
}

async function startGoogleSurface(ctx: RuntimeContext): Promise<{ edgeUrl: string }> {
	googleServer = Bun.serve({
		hostname: "127.0.0.1", port: 0,
		async fetch(request) {
			let payload: Json = null;
			try { const text = await request.text(); payload = text ? JSON.parse(text) : null; } catch { payload = null; }
			googleCaptures.push({ method: request.method, url: request.url, payload,
				fieldMask: request.headers.get("x-goog-fieldmask") });
			return Response.json({ places: [{ id: "ChIJzzlcLQGifDURm_JbQKHsEX4", displayName: { text: "Seoul" },
				formattedAddress: "Seoul, South Korea", location: { latitude: 37.5665, longitude: 126.978 },
				primaryType: "locality", types: ["locality", "political"], addressComponents: [
					{ longText: "Seoul", shortText: "Seoul", types: ["locality", "political"] },
					{ longText: "Seoul", shortText: "Seoul", types: ["administrative_area_level_1", "political"] },
					{ longText: "South Korea", shortText: "KR", types: ["country", "political"] },
				] }] });
		},
	});
	const fixtureUrl = `http://127.0.0.1:${googleServer.port}`;
	const handlerUrl = new URL("../functions/google-places/google_places_handler.ts", import.meta.url).href;
	const googleAdapterUrl = new URL("../functions/google-places/google_places_google_adapter.ts", import.meta.url).href;
	const supabaseAdapterUrl = new URL("../functions/google-places/google_places_supabase_adapter.ts", import.meta.url).href;
	const script = `
const fixtureUrl = Deno.args[0];
const handlerUrl = Deno.args[1];
const googleAdapterUrl = Deno.args[2];
const supabaseAdapterUrl = Deno.args[3];
const supabaseUrl = Deno.args[4];
const anonKey = Deno.args[5];
const nativeFetch = globalThis.fetch;
globalThis.fetch = (input, init) => {
  const requested = new URL(typeof input === "string" || input instanceof URL ? input.toString() : input.url);
  if (requested.hostname !== "places.googleapis.com") return nativeFetch(input, init);
  return nativeFetch(new URL(requested.pathname + requested.search, fixtureUrl), init);
};
const [{ createGooglePlacesHandler }, { createGooglePlacesUpstream }, { createGooglePlacesAuthenticator }] = await Promise.all([
  import(handlerUrl), import(googleAdapterUrl), import(supabaseAdapterUrl),
]);
const upstream = createGooglePlacesUpstream("local-fixture-key-never-recorded");
const handler = createGooglePlacesHandler({
  authenticate: createGooglePlacesAuthenticator(supabaseUrl, anonKey),
  searchGoogle: upstream.searchGoogle,
  fetchGooglePhoto: upstream.fetchGooglePhoto,
  nowEpochSeconds: () => 2000000000,
  createNonce: () => "00112233445566778899aabbccddeeff",
  signingKey: new TextEncoder().encode("verifier-signing-key-at-least-thirty-two-bytes"),
});
Deno.serve({ hostname: "127.0.0.1", port: 0, onListen: ({ port }) => console.log("GLOBAL_TRIP_EDGE_READY:" + port) }, handler);
`;
	edgeProcess = Bun.spawn(["deno", "eval", "--no-lock", script, fixtureUrl, handlerUrl, googleAdapterUrl, supabaseAdapterUrl, status.apiUrl.href, status.anonKey], { stdin: "ignore", stdout: "pipe", stderr: "pipe" });
	const ready = await waitForStreamMatch(edgeProcess.stdout, /^GLOBAL_TRIP_EDGE_READY:(\d+)$/m, 30_000, "google_edge_readiness_timeout");
	return { edgeUrl: `http://127.0.0.1:${ready.match[1]}` };
}
async function quotaState(ctx: RuntimeContext, name: string): Promise<Json> {
	return adminGet(name, `google_places_quota?user_id=in.(${ctx.ready.owner.id},${ctx.ready.outsider.id})&select=user_id,quota_kind,usage_count&order=user_id.asc,quota_kind.asc`);
}
async function edge(name: string, edgeUrl: string, payload: unknown, actorToken: string | null): Promise<HttpProof> {
	return http({ name, absoluteUrl: `${edgeUrl}/?action=search`, payload, token: actorToken });
}
async function verifyC5(ctx: RuntimeContext): Promise<void> {
	const { edgeUrl } = await startGoogleSurface(ctx);
	const quotaBeforeDenied = await quotaState(ctx, "google-quota-before-denials");
	const providerBefore = googleCaptures.length;
	const denied = await Promise.all([
		edge("google-anonymous-denied", edgeUrl, { query: "Seoul" }, null),
		edge("google-malformed-denied", edgeUrl, { query: "Seoul", unexpected: true }, ctx.tokens.owner),
		edge("google-cross-trip-context-denied", edgeUrl, { query: "Seoul", context: { tripId: ctx.ready.trip.id } }, ctx.tokens.outsider),
	]);
	check(denied.map((proof) => proof.status).sort().join(",") === "400,401,404", "anonymous, malformed, and cross-trip context requests return 401/400/404");
	const rejectionCodes = new Map(denied.map((proof) => [proof.name, field(object(proof.body), "error", z.string())]));
	check(rejectionCodes.get("google-anonymous-denied") === "unauthorized" && rejectionCodes.get("google-malformed-denied") === "invalid_request" && rejectionCodes.get("google-cross-trip-context-denied") === "context_not_found", "Google denials return their exact structured error codes");
	const quotaAfterDenied = await quotaState(ctx, "google-quota-after-denials");
	check(JSON.stringify(quotaAfterDenied) === JSON.stringify(quotaBeforeDenied) && googleCaptures.length === providerBefore, "denied and malformed requests consume no quota and never reach provider");

	const legacy = await edge("google-legacy-query-only", edgeUrl, { query: "Seoul" }, ctx.tokens.owner);
	expectStatus(legacy, 200);
	const legacyResult = object(array(object(legacy.body).results)[0]);
	check(legacyResult.provider === "google_places" && legacyResult.providerPlaceId === "ChIJzzlcLQGifDURm_JbQKHsEX4" && legacyResult.searchContext === null, "legacy query-only search remains successful with additive identity fields");
	const city = await edge("google-city-search", edgeUrl, { query: "Seoul", maxResultCount: 3, searchKind: "city", context: { tripId: ctx.ready.trip.id } }, ctx.tokens.owner);
	expectStatus(city, 200);
	const cityResult = object(array(object(city.body).results)[0]);
	check(cityResult.countryIso2 === "KR" && cityResult.admin1Name === "Seoul" && cityResult.cityName === "Seoul", "city search returns provider, country, admin, and city identity");
	check(!("timezone" in cityResult) && !("timeZone" in cityResult), "city result contains no timezone field or invented IANA zone");
	const scoped = await edge("google-scoped-place-search", edgeUrl, { query: "museum", searchKind: "place", context: { tripId: ctx.ready.trip.id, cityId: ctx.cities.zurich.city_id } }, ctx.tokens.owner);
	expectStatus(scoped, 200);
	const scopedResult = object(array(object(scoped.body).results)[0]);
	const scopedContext = object(field(scopedResult, "searchContext", jsonObjectSchema));
	check(field(scopedContext, "cityId", z.string().uuid()) === ctx.cities.zurich.city_id, "scoped search echoes resolved server context identity");
	check(googleCaptures.length === providerBefore + 3, "each successful search reaches the faithful provider exactly once");
	const [legacyUpstream, cityUpstream, scopedUpstream] = googleCaptures.slice(providerBefore);
	const legacyPayload = object(legacyUpstream.payload);
	const cityPayload = object(cityUpstream.payload);
	const scopedPayload = object(scopedUpstream.payload);
	check(legacyPayload.textQuery === "Seoul" && !("includedType" in legacyPayload) && !("locationBias" in legacyPayload), "legacy upstream request remains query-only");
	check(cityPayload.includedType === "locality", "city search uses Google's locality filter");
	const locationBias = object(field(scopedPayload, "locationBias", jsonObjectSchema));
	const circle = object(field(locationBias, "circle", jsonObjectSchema));
	const center = object(field(circle, "center", jsonObjectSchema));
	check(field(circle, "radius", z.number()) === 50_000 && field(center, "latitude", z.number()) === ctx.cities.zurich.latitude && field(center, "longitude", z.number()) === ctx.cities.zurich.longitude, "scoped place search uses server-resolved catalog coordinates and exact 50km bias");
	check([legacyUpstream, cityUpstream, scopedUpstream].every((capture) => capture.fieldMask?.includes("places.id") && capture.fieldMask?.includes("places.addressComponents")), "actual Google adapter requests provider and address identity fields");
	const quotaAfterSuccess = array(await quotaState(ctx, "google-quota-after-success")).map(object);
	const ownerQuota = quotaAfterSuccess.find((row) => field(row, "user_id", z.string().uuid()) === ctx.ready.owner.id && field(row, "quota_kind", z.string()) === "search");
	check(ownerQuota !== undefined && field(ownerQuota, "usage_count", z.number().int()) === 3, "real Supabase quota records exactly three successful owner searches");
	const serialized = JSON.stringify({ requests: [legacy, city, scoped], googleCaptures });
	check(!serialized.includes("local-fixture-key-never-recorded") && !serialized.toLowerCase().includes("authorization"), "proof contains no Google key, Authorization header, or access token");
}

async function stopOwnServers(): Promise<void> {
	if (edgeProcess !== null) {
		edgeProcess.kill();
		await withTimeout(edgeProcess.exited, 10_000, "google_edge_stop_timeout");
		edgeProcess = null;
	}
	if (googleServer !== null) {
		googleServer.stop(true);
		googleServer = null;
	}
}
async function cleanupTrackedDestinations(): Promise<void> {
	activeRequirement = "CLEANUP";
	if (destinationIds.size === 0) return;
	const filter = `destination_identities?id=in.(${[...destinationIds].join(",")})`;
	destinationCleanupBefore = await adminGet("destination-cleanup-before", `${filter}&select=id,scope,country_iso2,resolution_source&order=id.asc`);
	const beforeRows = array(destinationCleanupBefore).map(object);
	if (beforeRows.length !== destinationIds.size) throw new TypeError(`destination_cleanup_before_count:${beforeRows.length}/${destinationIds.size}`);
	const removed = await http({ name: "destination-cleanup-delete-tracked-only", path: filter, method: "DELETE", admin: true, prefer: "return=representation" });
	expectStatus(removed, 200);
	const removedIds = new Set(array(removed.body).map((value) => field(object(value), "id", z.string().uuid())));
	if (removedIds.size !== destinationIds.size || [...destinationIds].some((id) => !removedIds.has(id))) {
		throw new TypeError("destination_cleanup_deleted_set_mismatch");
	}
	destinationCleanupAfter = await adminGet("destination-cleanup-after", `${filter}&select=id,scope,country_iso2,resolution_source&order=id.asc`);
	if (array(destinationCleanupAfter).length !== 0) throw new TypeError("destination_cleanup_residue");
}
async function writeEvidence(): Promise<void> {
	const finishedAt = new Date().toISOString();
	const passed = requirements.filter((item) => item.status === "pass").length;
	const proof = {
		schemaVersion: 1,
		command: "MOYEO_LOCAL_SUPABASE_WORKDIR=/tmp/trip-supabase-st_01a08f6f bun run supabase/scripts/verify_global_trip_backend.ts --local-only",
		environment: { workdir: resolvedWorkdir, apiOrigin: status.apiUrl.origin, databaseOrigin: status.databaseUrl ? `${status.databaseUrl.protocol}//${status.databaseUrl.hostname}:${status.databaseUrl.port}` : null, loopbackValidatedBeforeWrites: true },
		startedAt, finishedAt, overallStatus: passed === 5 && cleanupFailures === 0 && destinationCleanupFailures === 0 ? "pass" : "fail",
		requirements, requests, googleUpstreamRequests: googleCaptures,
		redaction: { authorizationHeadersRecorded: false, apiKeysRecorded: false, serviceRoleKeysRecorded: false, accessTokensRecorded: false },
		cleanupReceipt: {
			fixtureCleanupFailures: cleanupFailures,
			trackedDestinationCount: destinationIds.size,
			destinationRowsBeforeDelete: Array.isArray(destinationCleanupBefore) ? destinationCleanupBefore.length : null,
			destinationRowsAfterDelete: Array.isArray(destinationCleanupAfter) ? destinationCleanupAfter.length : null,
			destinationCleanupFailures,
			ownEdgeProcessStopped: edgeProcess === null,
			ownGoogleFixtureStopped: googleServer === null,
			sharedSupabaseStoppedOrReset: false,
			cleanupScope: "GlobalTripFixture tracked synthetic trips/users, the exact verifier-tracked destination UUID set, and verifier-owned port-0 servers only",
		},
	};
	await mkdir(evidenceDirectory, { recursive: true });
	await writeFile(`${evidenceDirectory}/http-proof.json`, JSON.stringify(proof, null, 2));
	const lines = [
		"# Global-trip backend real-HTTP verification", "", `- Overall: **${proof.overallStatus.toUpperCase()}**`,
		`- Isolated workdir: \`${resolvedWorkdir}\``, `- API: \`${status.apiUrl.origin}\``,
		`- HTTP exchanges: ${requests.length}`, `- Cleanup failures: ${cleanupFailures ?? "not reached"}`, "",
		"## Requirements", "",
		...requirements.flatMap((item) => [
			`- ${item.status === "pass" ? "PASS" : "FAIL"} ${item.id}: ${item.title}`,
			...(item.error ? [`  - Error: \`${item.error.replaceAll("`", "'")}\``] : []),
			...item.assertions.map((assertion) => `  - ${assertion}`),
		]), "", "## Cleanup receipt", "",
		`- Fixture cleanup failures: ${cleanupFailures ?? "not reached"}`,
		`- Tracked destination identities: ${destinationIds.size}; before delete: ${Array.isArray(destinationCleanupBefore) ? destinationCleanupBefore.length : "not reached"}; after delete: ${Array.isArray(destinationCleanupAfter) ? destinationCleanupAfter.length : "not reached"}.`,
		`- Destination cleanup failures: ${destinationCleanupFailures}.`,
		"- Only verifier-owned port-0 HTTP servers were stopped.",
		"- The isolated Supabase stack was not stopped or reset.",
		"- Cleanup was limited to GlobalTripFixture-tracked synthetic records/users and the exact recorded destination UUID set; catalog rows were not modified.",
		"", "Full redacted request/response bodies are in `http-proof.json`.", "",
	];
	await writeFile(`${evidenceDirectory}/verification-summary.md`, lines.join("\n"));
}

let setupError: unknown = null;
try {
	await fixture.initialize();
	const ready = fixture.ready();
	context = {
		ready,
		tokens: { owner: await token(ready.owner), editor: await token(ready.editor), viewer: await token(ready.viewer), outsider: await token(ready.outsider) },
		cities: {}, destinations: {}, stops: {}, schedules: {},
	};
	await requirement("C1", "global destinations, stops, schedules, movement, and authorization", () => verifyC1(context!));
	await requirement("C2", "attendance is distinct from membership and financial participants", () => verifyC2(context!));
	await requirement("C3", "minor-unit currency, drafts, provenance, deterministic shares, and reviewed conversion", () => verifyC3(context!));
	// C5 uses the outsider's live Auth session for pre-quota context denial. C4
	// then performs only a direct Auth-cascade smoke check; V1 owns verification
	// of the established account-erasure workflow.
	await requirement("C5", "actual Google handler/adapters with local provider HTTP and real Auth/quota/context", () => verifyC5(context!));
	await requirement("C4", "private confirmed personal visit history and lifecycle", () => verifyC4(context!));
} catch (error) {
	setupError = error;
	requirements.push({ id: "SETUP", title: "isolated fixture and verifier setup", status: "fail", assertions: [], error: message(error) });
} finally {
	try { await stopOwnServers(); } catch (error) {
		requirements.push({ id: "TEARDOWN", title: "verifier-owned HTTP server teardown", status: "fail", assertions: [], error: message(error) });
	}
	try { cleanupFailures = await fixture.cleanup(); } catch (error) {
		cleanupFailures = -1;
		requirements.push({ id: "CLEANUP", title: "tracked synthetic resource cleanup", status: "fail", assertions: [], error: message(error) });
	}
	try { await cleanupTrackedDestinations(); } catch (error) {
		destinationCleanupFailures += 1;
		requirements.push({ id: "DESTINATION_CLEANUP", title: "tracked synthetic destination cleanup", status: "fail", assertions: [], error: message(error) });
	}
	await writeEvidence();
}
const failed = setupError !== null || cleanupFailures !== 0 || destinationCleanupFailures !== 0 || requirements.some((item) => item.status === "fail");
console.log(JSON.stringify({ status: failed ? "fail" : "pass", requirements: requirements.map(({ id, status, error }) => ({ id, status, ...(error ? { error } : {}) })), httpChecks: requests.length, cleanupFailures, evidenceDirectory }));
if (failed) process.exit(1);
