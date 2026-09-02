import {
	createClient,
	type SupabaseClient,
} from "../../../apps/web/node_modules/@supabase/supabase-js/dist/index.mjs";
import { readLocalSupabaseStatus } from "./local_supabase_status";
import {
	createRunMarker,
	type RunMarker,
	registerRunResource,
	sweepInterruptedRuns,
} from "./privacy_cleanup_support";
import { cleanupPrivacyFixture } from "./privacy_fixture_cleanup";
import {
	clientOptions,
	createSyntheticUser,
	HarnessSetupError,
	signInSyntheticUser,
} from "./privacy_test_support";

export type ReadyPrivacyFixture = {
	readonly admin: SupabaseClient;
	readonly a: SupabaseClient;
	readonly b: SupabaseClient;
	readonly c: SupabaseClient;
	readonly nonmember: SupabaseClient;
	readonly pending: SupabaseClient;
	readonly anonymous: SupabaseClient;
	readonly aId: string;
	readonly bId: string;
	readonly cId: string;
	readonly nonmemberId: string;
	readonly pendingId: string;
	readonly tripId: string;
	readonly webIndividualExpenseId: string;
};

/** Mutable lifecycle ledger: partial setup must remain cleanable. */
export class PrivacyFixture {
	private admin: SupabaseClient | undefined;
	private a: SupabaseClient | undefined;
	private b: SupabaseClient | undefined;
	private c: SupabaseClient | undefined;
	private nonmember: SupabaseClient | undefined;
	private pending: SupabaseClient | undefined;
	private anonymous: SupabaseClient | undefined;
	private readonly userIds: string[] = [];
	private readonly objectPaths: string[] = [];
	private readonly extraTripIds: string[] = [];
	private tripId: string | undefined;
	private webIndividualExpenseId: string | undefined;
	private runMarker: RunMarker | undefined;

	async initialize(): Promise<void> {
		const status = readLocalSupabaseStatus();
		this.admin = createClient(
			status.apiUrl.href,
			status.serviceRoleKey,
			clientOptions,
		);
		await sweepInterruptedRuns(this.admin);
		this.runMarker = await createRunMarker();
		this.a = createClient(status.apiUrl.href, status.anonKey, clientOptions);
		this.b = createClient(status.apiUrl.href, status.anonKey, clientOptions);
		this.c = createClient(status.apiUrl.href, status.anonKey, clientOptions);
		this.nonmember = createClient(
			status.apiUrl.href,
			status.anonKey,
			clientOptions,
		);
		this.pending = createClient(
			status.apiUrl.href,
			status.anonKey,
			clientOptions,
		);
		this.anonymous = createClient(
			status.apiUrl.href,
			status.anonKey,
			clientOptions,
		);

		const signedInClients = [
			this.a,
			this.b,
			this.c,
			this.nonmember,
			this.pending,
		] as const;
		for (const client of signedInClients) {
			const userId = crypto.randomUUID();
			await registerRunResource(this.runMarker, { kind: "user", id: userId });
			const user = await createSyntheticUser(
				this.admin,
				this.runMarker.label,
				userId,
			);
			this.userIds.push(userId);
			await signInSyntheticUser(client, user.credentials);
		}

		const readyUsers = this.requireUsers();
		this.tripId = crypto.randomUUID();
		await registerRunResource(this.runMarker, {
			kind: "trip",
			id: this.tripId,
		});
		const tripWrite = await this.b.from("trips").insert({
			id: this.tripId,
			title: this.runMarker.label,
			start_date: "2026-01-01",
			end_date: "2026-01-02",
			base_currency: "KRW",
			created_by: readyUsers.bId,
		});
		if (tripWrite.error !== null) {
			throw new HarnessSetupError("create_trip");
		}

		const memberWrite = await this.admin.from("trip_members").insert([
			{
				trip_id: this.tripId,
				user_id: readyUsers.bId,
				role: "owner",
				status: "accepted",
				joined_at: new Date().toISOString(),
			},
			{
				trip_id: this.tripId,
				user_id: readyUsers.aId,
				role: "editor",
				status: "accepted",
				joined_at: new Date().toISOString(),
			},
			{
				trip_id: this.tripId,
				user_id: readyUsers.cId,
				role: "viewer",
				status: "accepted",
				joined_at: new Date().toISOString(),
			},
		]);
		if (memberWrite.error !== null) {
			throw new HarnessSetupError("create_members");
		}

		this.webIndividualExpenseId = crypto.randomUUID();
		const expenseWrite = await this.a.from("expenses").insert({
			id: this.webIndividualExpenseId,
			trip_id: this.tripId,
			title: crypto.randomUUID(),
			total_amount: 1,
			currency: "KRW",
			fx_rate: 1,
			paid_by: readyUsers.aId,
			split_type: "equal",
			expense_date: "2026-01-01",
			created_by: readyUsers.aId,
			usage_type: "individual",
			memo: "{",
		});
		if (expenseWrite.error !== null) {
			throw new HarnessSetupError("create_expense");
		}
	}

	ready(): ReadyPrivacyFixture {
		const users = this.requireUsers();
		if (
			this.admin === undefined ||
			this.a === undefined ||
			this.b === undefined ||
			this.c === undefined ||
			this.nonmember === undefined ||
			this.pending === undefined ||
			this.anonymous === undefined ||
			this.tripId === undefined ||
			this.webIndividualExpenseId === undefined
		) {
			throw new HarnessSetupError("incomplete_fixture");
		}
		return {
			admin: this.admin,
			a: this.a,
			b: this.b,
			c: this.c,
			nonmember: this.nonmember,
			pending: this.pending,
			anonymous: this.anonymous,
			...users,
			tripId: this.tripId,
			webIndividualExpenseId: this.webIndividualExpenseId,
		};
	}

	async trackObject(path: string): Promise<void> {
		this.objectPaths.push(path);
		if (this.runMarker === undefined) {
			throw new HarnessSetupError("incomplete_fixture");
		}
		await registerRunResource(this.runMarker, { kind: "object", path });
	}

	async trackExtraTrip(tripId: string): Promise<void> {
		this.extraTripIds.push(tripId);
		if (this.runMarker === undefined) {
			throw new HarnessSetupError("incomplete_fixture");
		}
		await registerRunResource(this.runMarker, { kind: "trip", id: tripId });
	}

	async cleanup(): Promise<number> {
		return cleanupPrivacyFixture({
			admin: this.admin,
			signedInClients: [
				this.a,
				this.b,
				this.c,
				this.nonmember,
				this.pending,
			],
			resources: {
				userIds: this.userIds,
				tripIds: [
					...(this.tripId === undefined ? [] : [this.tripId]),
					...this.extraTripIds,
				],
				objectPaths: this.objectPaths,
			},
			primaryTripId: this.tripId,
			extraTripIds: this.extraTripIds,
			runMarker: this.runMarker,
		});
	}

	private requireUsers(): {
		readonly aId: string;
		readonly bId: string;
		readonly cId: string;
		readonly nonmemberId: string;
		readonly pendingId: string;
	} {
		const aId = this.userIds[0];
		const bId = this.userIds[1];
		const cId = this.userIds[2];
		const nonmemberId = this.userIds[3];
		const pendingId = this.userIds[4];
		if (
			aId === undefined ||
			bId === undefined ||
			cId === undefined ||
			nonmemberId === undefined ||
			pendingId === undefined
		) {
			throw new HarnessSetupError("incomplete_fixture");
		}
		return { aId, bId, cId, nonmemberId, pendingId };
	}
}
