import { z } from "zod";

const statusOutputSchema = z
	.object({
		API_URL: z.string().url().optional(),
		ANON_KEY: z.string().min(1).optional(),
		SERVICE_ROLE_KEY: z.string().min(1).optional(),
		DB_URL: z.string().url().optional(),
		api_url: z.string().url().optional(),
		anon_key: z.string().min(1).optional(),
		service_role_key: z.string().min(1).optional(),
		db_url: z.string().url().optional(),
	})
	.passthrough();

export type LocalSupabaseStatus = {
	readonly apiUrl: URL;
	readonly anonKey: string;
	readonly serviceRoleKey: string;
	readonly databaseUrl: URL | null;
};

export const LOCAL_SUPABASE_WORKDIR_ENV = "MOYEO_LOCAL_SUPABASE_WORKDIR";

const LOCAL_API_HOSTS = ["127.0.0.1", "localhost"] as const;
const localApiHostSchema = z.enum(LOCAL_API_HOSTS);

type LocalStatusErrorReason =
	| "status_command_failed"
	| "invalid_json"
	| "unsupported_shape"
	| "missing_fields"
	| "remote_host";

export class LocalStatusError extends Error {
	override readonly name = "LocalStatusError";

	constructor(
		readonly reason: LocalStatusErrorReason,
		message: string,
		options?: ErrorOptions,
	) {
		super(message, options);
	}
}

export function parseLocalSupabaseStatus(
	rawStatus: string,
): LocalSupabaseStatus {
	let decoded: unknown;
	try {
		decoded = JSON.parse(rawStatus);
	} catch (error) {
		if (error instanceof SyntaxError) {
			throw new LocalStatusError(
				"invalid_json",
				"Supabase status did not return valid JSON",
				{ cause: error },
			);
		}
		throw error;
	}

	const parsed = statusOutputSchema.safeParse(decoded);
	if (!parsed.success) {
		throw new LocalStatusError(
			"unsupported_shape",
			"Supabase status JSON has an unsupported shape",
		);
	}

	const apiUrl = parsed.data.API_URL ?? parsed.data.api_url;
	const anonKey = parsed.data.ANON_KEY ?? parsed.data.anon_key;
	const serviceRoleKey =
		parsed.data.SERVICE_ROLE_KEY ?? parsed.data.service_role_key;
	const databaseUrl = parsed.data.DB_URL ?? parsed.data.db_url;
	if (
		apiUrl === undefined ||
		anonKey === undefined ||
		serviceRoleKey === undefined
	) {
		throw new LocalStatusError(
			"missing_fields",
			"Supabase status JSON is missing required local fields",
		);
	}

	const schemeSeparatorIndex = apiUrl.indexOf("://");
	const authorityStart = schemeSeparatorIndex + 3;
	const authoritySuffix = apiUrl.slice(authorityStart);
	const authorityEndOffset = authoritySuffix.search(/[/?#]/);
	const authority =
		authorityEndOffset === -1
			? authoritySuffix
			: authoritySuffix.slice(0, authorityEndOffset);
	const portSeparatorIndex = authority.lastIndexOf(":");
	const originalHostname =
		portSeparatorIndex === -1
			? authority
			: authority.slice(0, portSeparatorIndex);
	const originalHost = localApiHostSchema.safeParse(originalHostname);
	if (
		schemeSeparatorIndex === -1 ||
		authority.includes("@") ||
		!originalHost.success
	) {
		throw new LocalStatusError(
			"remote_host",
			"Supabase API hostname must be an exact loopback host",
		);
	}

	const parsedApiUrl = new URL(apiUrl);
	const parsedDatabaseUrl =
		databaseUrl === undefined ? null : new URL(databaseUrl);
	if (
		parsedDatabaseUrl !== null &&
		!localApiHostSchema.safeParse(parsedDatabaseUrl.hostname).success
	) {
		throw new LocalStatusError(
			"remote_host",
			"Supabase database hostname must be an exact loopback host",
		);
	}
	return {
		apiUrl: parsedApiUrl,
		anonKey,
		serviceRoleKey,
		databaseUrl: parsedDatabaseUrl,
	};
}

export function resolveLocalSupabaseStatusWorkdir(
	environment: Readonly<Record<string, string | undefined>>,
): string | undefined {
	const configured = environment[LOCAL_SUPABASE_WORKDIR_ENV];
	return configured === undefined || configured.length === 0
		? undefined
		: configured;
}

export function readLocalSupabaseStatus(): LocalSupabaseStatus {
	const workdir = resolveLocalSupabaseStatusWorkdir(Bun.env);
	const statusProcess = Bun.spawnSync(["supabase", "status", "-o", "json"], {
		stdout: "pipe",
		stderr: "pipe",
		...(workdir === undefined ? {} : { cwd: workdir }),
	});
	if (statusProcess.exitCode !== 0) {
		throw new LocalStatusError(
			"status_command_failed",
			"Local Supabase status command failed",
		);
	}

	return parseLocalSupabaseStatus(
		new TextDecoder().decode(statusProcess.stdout),
	);
}
