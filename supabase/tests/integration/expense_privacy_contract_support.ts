import type { SupabaseClient } from "../../../apps/web/node_modules/@supabase/supabase-js/dist/index.mjs";
import type { ReadyPrivacyFixture } from "./expense_privacy_fixture";

const creatorKinds = ["a", "b"] as const;
export type CreatorKind = (typeof creatorKinds)[number];

export class ContractUnavailableError extends Error {
	override readonly name = "ContractUnavailableError";

	constructor(readonly capability: string) {
		super(`Todo 7 contract capability is unavailable: ${capability}`);
	}
}

export type ContractSeedResult =
	| { readonly kind: "ready"; readonly id: string }
	| { readonly kind: "missing"; readonly capability: string };

function assertNever(value: never): never {
	throw new ContractUnavailableError(`unsupported_variant_${String(value)}`);
}

function creator(
	fixture: ReadyPrivacyFixture,
	kind: CreatorKind,
): {
	readonly client: SupabaseClient;
	readonly id: string;
} {
	switch (kind) {
		case "a":
			return { client: fixture.a, id: fixture.aId };
		case "b":
			return { client: fixture.b, id: fixture.bId };
		default:
			return assertNever(kind);
	}
}

export function requireSeed(result: ContractSeedResult): string {
	switch (result.kind) {
		case "ready":
			return result.id;
		case "missing":
			throw new ContractUnavailableError(result.capability);
		default:
			return assertNever(result);
	}
}

export async function requireCanonicalSchema(
	fixture: ReadyPrivacyFixture,
): Promise<void> {
	const probe = await fixture.admin
		.from("expenses")
		.select("id,visibility")
		.eq("id", fixture.webIndividualExpenseId)
		.maybeSingle();
	if (probe.error !== null) {
		throw new ContractUnavailableError("visibility_schema");
	}
}

export async function seedPrivateExpense(
	fixture: ReadyPrivacyFixture,
	kind: CreatorKind,
): Promise<ContractSeedResult> {
	const selectedCreator = creator(fixture, kind);
	const id = crypto.randomUUID();
	const write = await selectedCreator.client.from("expenses").insert({
		id,
		trip_id: fixture.tripId,
		title: crypto.randomUUID(),
		total_amount: 1,
		currency: "KRW",
		fx_rate: 1,
		paid_by: selectedCreator.id,
		split_type: "equal",
		expense_date: "2026-01-01",
		created_by: selectedCreator.id,
		usage_type: "individual",
		visibility: "private",
		memo: JSON.stringify({
			payerType: "personal",
			usageType: "private",
			isDeposit: false,
			isRequest: false,
		}),
	});
	if (write.error !== null) {
		return { kind: "missing", capability: "canonical_private_insert" };
	}
	return { kind: "ready", id };
}

export async function seedTripExpense(
	fixture: ReadyPrivacyFixture,
	kind: CreatorKind,
): Promise<ContractSeedResult> {
	const selectedCreator = creator(fixture, kind);
	const id = crypto.randomUUID();
	const write = await selectedCreator.client.from("expenses").insert({
		id,
		trip_id: fixture.tripId,
		title: crypto.randomUUID(),
		total_amount: 1,
		currency: "KRW",
		fx_rate: 1,
		paid_by: selectedCreator.id,
		split_type: "equal",
		expense_date: "2026-01-01",
		created_by: selectedCreator.id,
		usage_type: "individual",
		visibility: "trip",
		memo: JSON.stringify({ payerType: "personal", isDeposit: false }),
	});
	if (write.error !== null) {
		return { kind: "missing", capability: "canonical_trip_insert" };
	}
	return { kind: "ready", id };
}

export async function seedDepositRequest(
	fixture: ReadyPrivacyFixture,
): Promise<ContractSeedResult> {
	const id = crypto.randomUUID();
	const write = await fixture.b.from("expenses").insert({
		id,
		trip_id: fixture.tripId,
		title: crypto.randomUUID(),
		total_amount: 1,
		currency: "KRW",
		fx_rate: 1,
		paid_by: fixture.aId,
		split_type: "equal",
		expense_date: "2026-01-01",
		created_by: fixture.bId,
		usage_type: "shared",
		visibility: "trip",
		memo: JSON.stringify({
			payerType: "shared",
			isDeposit: true,
			isRequest: true,
			requestStatus: "pending",
		}),
	});
	if (write.error !== null) {
		return { kind: "missing", capability: "canonical_deposit_insert" };
	}
	return { kind: "ready", id };
}
