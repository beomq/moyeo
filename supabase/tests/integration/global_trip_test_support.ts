import {
	createClient,
	type SupabaseClient,
} from "@supabase/supabase-js";
import { z } from "zod";
import {
	createRunMarker,
	registerRunResource,
	type RunMarker,
	sweepInterruptedRuns,
} from "./privacy_cleanup_support";
import { cleanupPrivacyFixture } from "./privacy_fixture_cleanup";
import {
	clientOptions,
	createSyntheticUser,
	type SyntheticCredentials,
} from "./privacy_test_support";
import { readLocalSupabaseStatus } from "./local_supabase_status";

export {
	runLocalSql,
	waitForBlockedTransactions,
} from "./local_database_support";
export { readLocalSupabaseStatus } from "./local_supabase_status";

const uuidSchema = z.string().uuid();

export const GLOBAL_TRIP_TEST_DATA = {
	trip: {
		title: "global-trip-contract",
		startDate: "2026-09-01",
		endDate: "2026-09-30",
		baseCurrency: "KRW",
	},
	locations: {
		zurich: { countryIso2: "CH", cityName: "Zürich", timezone: "Europe/Zurich" },
		milano: { countryIso2: "IT", cityName: "Milano", timezone: "Europe/Rome" },
		london: { countryIso2: "GB", cityName: "London", timezone: "Europe/London" },
		newYork: { countryIso2: "US", cityName: "New York", timezone: "America/New_York" },
		losAngeles: { countryIso2: "US", cityName: "Los Angeles", timezone: "America/Los_Angeles" },
		lima: { countryIso2: "PE", cityName: "Lima", timezone: "America/Lima" },
	},
	currency: {
		base: "KRW",
		originals: ["CHF", "EUR", "GBP"],
		confirmedTotalMinor: 490_000,
		equalSplitMinor: [163_334, 163_333, 163_333],
	},
} as const;

export type GlobalTripActor = {
	readonly id: string;
	readonly credentials: SyntheticCredentials;
	readonly client: SupabaseClient;
};

export type GlobalTripRecord = {
	readonly id: string;
	readonly title: string;
};

export type ReadyGlobalTripFixture = {
	readonly runId: string;
	readonly admin: SupabaseClient;
	readonly anonymous: SupabaseClient;
	readonly owner: GlobalTripActor;
	readonly editor: GlobalTripActor;
	readonly viewer: GlobalTripActor;
	readonly outsider: GlobalTripActor;
	readonly trip: GlobalTripRecord;
	readonly outsiderTrip: GlobalTripRecord;
};

type ActorRole = "owner" | "editor" | "viewer" | "outsider";

/**
 * Baseline-only global-trip fixture. It deliberately creates no P2+ tables or
 * RPC rows, so a missing feature contract is observed by the test action.
 */
export class GlobalTripFixture {
	private admin: SupabaseClient | undefined;
	private anonymous: SupabaseClient | undefined;
	private marker: RunMarker | undefined;
	private readonly actors = new Map<ActorRole, GlobalTripActor>();
	private readonly userIds: string[] = [];
	private readonly tripIds: string[] = [];
	private readonly objectPaths: string[] = [];
	private mainTrip: GlobalTripRecord | undefined;
	private otherTrip: GlobalTripRecord | undefined;

	async initialize(): Promise<void> {
		if (this.marker !== undefined) {
			throw new TypeError("global_trip_fixture_already_initialized");
		}
		const status = readLocalSupabaseStatus();
		this.admin = createClient(
			status.apiUrl.href,
			status.serviceRoleKey,
			clientOptions,
		);
		await sweepInterruptedRuns(this.admin);
		this.marker = await createRunMarker();
		this.anonymous = createClient(
			status.apiUrl.href,
			status.anonKey,
			clientOptions,
		);

		for (const role of ["owner", "editor", "viewer", "outsider"] as const) {
			const id = crypto.randomUUID();
			await registerRunResource(this.marker, { kind: "user", id });
			this.userIds.push(id);
			const user = await createSyntheticUser(
				this.admin,
				`${this.marker.label}-${role}`,
				id,
			);
			const client = createClient(
				status.apiUrl.href,
				status.anonKey,
				clientOptions,
			);
			const signedIn = await client.auth.signInWithPassword(user.credentials);
			if (signedIn.error !== null) {
				throw new TypeError(`global_trip_fixture_sign_in:${role}`);
			}
			this.actors.set(role, { id, credentials: user.credentials, client });
		}

		const owner = this.requireActor("owner");
		const outsider = this.requireActor("outsider");
		this.mainTrip = await this.createTrip("main", owner.id);
		this.otherTrip = await this.createTrip("outsider", outsider.id);
		const memberships = await this.admin.from("trip_members").insert([
			{
				trip_id: this.mainTrip.id,
				user_id: owner.id,
				role: "owner",
				status: "accepted",
				joined_at: new Date().toISOString(),
			},
			{
				trip_id: this.mainTrip.id,
				user_id: this.requireActor("editor").id,
				role: "editor",
				status: "accepted",
				joined_at: new Date().toISOString(),
			},
			{
				trip_id: this.mainTrip.id,
				user_id: this.requireActor("viewer").id,
				role: "viewer",
				status: "accepted",
				joined_at: new Date().toISOString(),
			},
			{
				trip_id: this.otherTrip.id,
				user_id: outsider.id,
				role: "owner",
				status: "accepted",
				joined_at: new Date().toISOString(),
			},
		]);
		if (memberships.error !== null) {
			throw new TypeError("global_trip_fixture_create_memberships");
		}
	}

	ready(): ReadyGlobalTripFixture {
		if (
			this.admin === undefined ||
			this.anonymous === undefined ||
			this.marker === undefined ||
			this.mainTrip === undefined ||
			this.otherTrip === undefined
		) {
			throw new TypeError("global_trip_fixture_not_ready");
		}
		return {
			runId: this.marker.name,
			admin: this.admin,
			anonymous: this.anonymous,
			owner: this.requireActor("owner"),
			editor: this.requireActor("editor"),
			viewer: this.requireActor("viewer"),
			outsider: this.requireActor("outsider"),
			trip: this.mainTrip,
			outsiderTrip: this.otherTrip,
		};
	}

	async trackTrip(tripIdInput: string): Promise<void> {
		const tripId = uuidSchema.parse(tripIdInput);
		const marker = this.requireMarker();
		await registerRunResource(marker, { kind: "trip", id: tripId });
		this.tripIds.push(tripId);
	}

	async trackObject(path: string): Promise<void> {
		if (path.length === 0) throw new TypeError("global_trip_empty_object_path");
		const marker = this.requireMarker();
		await registerRunResource(marker, { kind: "object", path });
		this.objectPaths.push(path);
	}

	async cleanup(): Promise<number> {
		return cleanupPrivacyFixture({
			admin: this.admin,
			signedInClients: [...this.actors.values()].map((actor) => actor.client),
			resources: {
				userIds: this.userIds,
				tripIds: this.tripIds,
				objectPaths: this.objectPaths,
			},
			primaryTripId: this.mainTrip?.id,
			extraTripIds: this.tripIds.filter((id) => id !== this.mainTrip?.id),
			runMarker: this.marker,
		});
	}

	private async createTrip(
		suffix: string,
		createdBy: string,
	): Promise<GlobalTripRecord> {
		if (this.admin === undefined) throw new TypeError("global_trip_admin_missing");
		const id = crypto.randomUUID();
		await this.trackTrip(id);
		const title = `${this.requireMarker().label}-${suffix}`;
		const created = await this.admin.from("trips").insert({
			id,
			title,
			start_date: GLOBAL_TRIP_TEST_DATA.trip.startDate,
			end_date: GLOBAL_TRIP_TEST_DATA.trip.endDate,
			base_currency: GLOBAL_TRIP_TEST_DATA.trip.baseCurrency,
			created_by: createdBy,
		});
		if (created.error !== null) {
			throw new TypeError(`global_trip_fixture_create_trip:${suffix}`);
		}
		return { id, title };
	}

	private requireActor(role: ActorRole): GlobalTripActor {
		const actor = this.actors.get(role);
		if (actor === undefined) throw new TypeError(`global_trip_actor_missing:${role}`);
		return actor;
	}

	private requireMarker(): RunMarker {
		if (this.marker === undefined) {
			throw new TypeError("global_trip_marker_missing");
		}
		return this.marker;
	}
}

export async function createGlobalTripFixture(): Promise<GlobalTripFixture> {
	const fixture = new GlobalTripFixture();
	try {
		await fixture.initialize();
		return fixture;
	} catch (error) {
		await fixture.cleanup();
		throw error;
	}
}

export type StreamMatch = {
	readonly match: RegExpMatchArray;
	readonly output: string;
};

export async function waitForStreamMatch(
	stream: ReadableStream<Uint8Array>,
	pattern: RegExp,
	timeoutMs = 10_000,
	timeoutCode = "stream_match_timeout",
): Promise<StreamMatch> {
	const reader = stream.getReader();
	const decoder = new TextDecoder();
	let output = "";
	const deadline = Date.now() + timeoutMs;
	try {
		while (true) {
			pattern.lastIndex = 0;
			const match = output.match(pattern);
			if (match !== null) return { match, output };
			const remaining = deadline - Date.now();
			if (remaining <= 0) throw new TypeError(timeoutCode);
			const chunk = await withTimeout(reader.read(), remaining, timeoutCode);
			if (chunk.done) throw new TypeError(`${timeoutCode}:stream_closed`);
			output += decoder.decode(chunk.value, { stream: true });
		}
	} finally {
		reader.releaseLock();
	}
}

export async function withTimeout<T>(
	operation: Promise<T>,
	timeoutMs: number,
	timeoutCode = "operation_timeout",
): Promise<T> {
	let timer: ReturnType<typeof setTimeout> | undefined;
	const timeout = new Promise<never>((_resolve, reject) => {
		timer = setTimeout(() => reject(new TypeError(timeoutCode)), timeoutMs);
	});
	try {
		return await Promise.race([operation, timeout]);
	} finally {
		if (timer !== undefined) clearTimeout(timer);
	}
}

/** Persistent local psql process for deterministic transaction and lock tests. */
export class LocalSqlSession {
	private readonly reader: ReadableStreamDefaultReader<Uint8Array>;
	private readonly decoder = new TextDecoder();
	private output = "";
	private closed = false;

	private constructor(
		private readonly processHandle: Bun.Subprocess<"pipe", "pipe", "pipe">,
	) {
		this.reader = processHandle.stdout.getReader();
	}

	static async open(): Promise<LocalSqlSession> {
		const databaseUrl = readLocalSupabaseStatus().databaseUrl;
		if (databaseUrl === null) throw new TypeError("local_database_url_missing");
		const processHandle = Bun.spawn(
			[
				"psql",
				databaseUrl.href,
				"--no-psqlrc",
				"--quiet",
				"--tuples-only",
				"--no-align",
				"--set",
				"ON_ERROR_STOP=1",
			],
			{ stdin: "pipe", stdout: "pipe", stderr: "pipe" },
		);
		const session = new LocalSqlSession(processHandle);
		const ready = `GLOBAL_TRIP_SQL_READY_${crypto.randomUUID()}`;
		await session.send(`\\echo ${ready}`);
		await session.waitFor(new RegExp(`^${ready}$`, "m"));
		return session;
	}

	async send(sql: string): Promise<void> {
		if (this.closed) throw new TypeError("local_sql_session_closed");
		this.processHandle.stdin.write(`${sql}\n`);
		await this.processHandle.stdin.flush();
	}

	async waitFor(pattern: RegExp, timeoutMs = 10_000): Promise<StreamMatch> {
		const deadline = Date.now() + timeoutMs;
		while (true) {
			pattern.lastIndex = 0;
			const match = this.output.match(pattern);
			if (match !== null) return { match, output: this.output };
			const remaining = deadline - Date.now();
			if (remaining <= 0) throw new TypeError("local_sql_output_timeout");
			const chunk = await withTimeout(
				this.reader.read(),
				remaining,
				"local_sql_output_timeout",
			);
			if (chunk.done) throw new TypeError("local_sql_session_exited");
			this.output += this.decoder.decode(chunk.value, { stream: true });
		}
	}

	async close(commit = false): Promise<void> {
		if (this.closed) return;
		this.closed = true;
		this.processHandle.stdin.write(`${commit ? "commit" : "rollback"};\\q\n`);
		this.processHandle.stdin.end();
		this.reader.releaseLock();
		if ((await this.processHandle.exited) !== 0) {
			throw new TypeError("local_sql_session_close_failed");
		}
	}
}
