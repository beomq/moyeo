export type MigrationEnvironment = Readonly<Record<string, string | undefined>>;

const canonicalAuthorityPattern =
	/^http:\/\/(127\.0\.0\.1|localhost)(?::([1-9][0-9]{0,4}))?\/?$/u;

export class ReceiptMigrationConfigError extends Error {
	override readonly name = "ReceiptMigrationConfigError";

	constructor(
		readonly code:
			| "loopback_required"
			| "missing_configuration"
			| "invalid_arguments",
	) {
		super(code);
	}
}

function rejectLoopbackAuthority(): never {
	throw new ReceiptMigrationConfigError("loopback_required");
}

export function parseCanonicalLoopbackSupabaseUrl(
	environment: MigrationEnvironment,
): URL {
	const rawUrl = environment.SUPABASE_URL;
	if (rawUrl === undefined) {
		throw new ReceiptMigrationConfigError("missing_configuration");
	}
	const match = canonicalAuthorityPattern.exec(rawUrl);
	if (match === null) return rejectLoopbackAuthority();
	const authority = match[1];
	if (authority === undefined) return rejectLoopbackAuthority();
	const portText = match[2];
	if (portText !== undefined) {
		const port = Number(portText);
		if (!Number.isInteger(port) || port < 1 || port > 65_535) {
			return rejectLoopbackAuthority();
		}
	}
	try {
		const parsed = new URL(rawUrl);
		if (
			parsed.protocol !== "http:" ||
			parsed.hostname !== authority ||
			parsed.username.length > 0 ||
			parsed.password.length > 0 ||
			parsed.pathname !== "/" ||
			parsed.search.length > 0 ||
			parsed.hash.length > 0
		) {
			return rejectLoopbackAuthority();
		}
		return parsed;
	} catch (error) {
		if (error instanceof TypeError) return rejectLoopbackAuthority();
		throw error;
	}
}

export function requireMigrationServiceRoleKey(
	environment: MigrationEnvironment,
): string {
	const serviceRoleKey = environment.SUPABASE_SERVICE_ROLE_KEY;
	if (serviceRoleKey === undefined || serviceRoleKey.length === 0) {
		throw new ReceiptMigrationConfigError("missing_configuration");
	}
	return serviceRoleKey;
}
