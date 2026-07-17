import type { SupabaseClient } from "../../../apps/web/node_modules/@supabase/supabase-js/dist/index.mjs";

type HarnessStage =
	| "create_user"
	| "sign_in"
	| "create_trip"
	| "create_members"
	| "create_expense"
	| "upload_object"
	| "incomplete_fixture";

export class HarnessSetupError extends Error {
	override readonly name = "HarnessSetupError";

	constructor(readonly stage: HarnessStage) {
		super(`Local privacy harness failed during ${stage}`);
	}
}

export type SyntheticCredentials = {
	readonly email: string;
	readonly password: string;
};

export type SyntheticUser = {
	readonly id: string;
	readonly credentials: SyntheticCredentials;
};

export const clientOptions = {
	auth: {
		persistSession: false,
		autoRefreshToken: false,
		detectSessionInUrl: false,
	},
} as const;

export async function createSyntheticUser(
	admin: SupabaseClient,
	namespace: string,
	userId: string,
): Promise<SyntheticUser> {
	const nonce = crypto.randomUUID();
	const credentials = {
		email: `${namespace}-${nonce}@example.invalid`,
		password: `${crypto.randomUUID()}Aa1!`,
	};
	const created = await admin.auth.admin.createUser({
		...credentials,
		id: userId,
		email_confirm: true,
	});
	if (created.error !== null) {
		throw new HarnessSetupError("create_user");
	}
	if (created.data.user.id !== userId) {
		throw new HarnessSetupError("create_user");
	}
	return { id: userId, credentials };
}

export async function signInSyntheticUser(
	client: SupabaseClient,
	credentials: SyntheticCredentials,
): Promise<void> {
	const signedIn = await client.auth.signInWithPassword(credentials);
	if (signedIn.error !== null) {
		throw new HarnessSetupError("sign_in");
	}
}
