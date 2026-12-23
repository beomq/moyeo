import { describe, expect, it } from "bun:test";
import {
	LOCAL_SUPABASE_WORKDIR_ENV,
	LocalStatusError,
	parseLocalSupabaseStatus,
	resolveLocalSupabaseStatusWorkdir,
} from "./local_supabase_status";

const hostileHostCases = [
	{
		name: "numeric loopback lookalike",
		apiUrl: "https://127.0.0.1.example.invalid",
	},
	{
		name: "named loopback lookalike",
		apiUrl: "https://localhost.example.invalid",
	},
	{ name: "single-integer IPv4 spelling", apiUrl: "http://2130706433:54321" },
	{ name: "hexadecimal IPv4 spelling", apiUrl: "http://0x7f000001:54321" },
	{ name: "octal IPv4 spelling", apiUrl: "http://0177.0.0.1:54321" },
	{ name: "shortened IPv4 spelling", apiUrl: "http://127.1:54321" },
	{ name: "userinfo authority", apiUrl: "http://local-user@localhost:54321" },
	{ name: "trailing-dot hostname", apiUrl: "http://localhost.:54321" },
] as const;

const localHostCases = [
	{ name: "numeric exact loopback", apiUrl: "http://127.0.0.1:54321" },
	{ name: "named exact loopback", apiUrl: "http://localhost:54321" },
] as const;

describe("expense privacy local harness guard", () => {
	it("aborts a non-loopback status before auth client creation", () => {
		// Given
		const syntheticRemoteStatus = JSON.stringify({
			API_URL: "https://project.example.invalid",
			ANON_KEY: "synthetic-anon",
			SERVICE_ROLE_KEY: "synthetic-service-role",
		});
		let clientCreationCount = 0;

		// When
		const runGuardedClientCreation = (): void => {
			parseLocalSupabaseStatus(syntheticRemoteStatus);
			clientCreationCount += 1;
		};

		// Then
		expect(runGuardedClientCreation).toThrow("loopback");
		expect(clientCreationCount).toBe(0);
	});

	for (const hostCase of hostileHostCases) {
		it(`rejects a ${hostCase.name} before auth client creation`, () => {
			// Given
			const status = JSON.stringify({
				API_URL: hostCase.apiUrl,
				ANON_KEY: "synthetic-anon",
				SERVICE_ROLE_KEY: "synthetic-service-role",
			});
			let clientCreationCount = 0;

			// When
			const parse = (): void => {
				parseLocalSupabaseStatus(status);
				clientCreationCount += 1;
			};

			// Then
			expect(parse).toThrow("exact loopback host");
			expect(clientCreationCount).toBe(0);
		});
	}

	for (const hostCase of localHostCases) {
		it(`accepts a ${hostCase.name} hostname`, () => {
			// Given
			const status = JSON.stringify({
				API_URL: hostCase.apiUrl,
				ANON_KEY: "synthetic-anon",
				SERVICE_ROLE_KEY: "synthetic-service-role",
			});

			// When
			const parsed = parseLocalSupabaseStatus(status);

			// Then
			expect(parsed.apiUrl.hostname).toBe(new URL(hostCase.apiUrl).hostname);
			expect(
				resolveLocalSupabaseStatusWorkdir({
					[LOCAL_SUPABASE_WORKDIR_ENV]: "/tmp/isolated-supabase",
				}),
			).toBe("/tmp/isolated-supabase");
			expect(resolveLocalSupabaseStatusWorkdir({})).toBeUndefined();
		});
	}

	it.each([
		"",
		"{",
	])("rejects malformed status JSON with a typed error", (malformedStatus) => {
		// Given
		// When
		const parse = (): void => {
			parseLocalSupabaseStatus(malformedStatus);
		};

		// Then
		expect(parse).toThrow(LocalStatusError);
		expect(parse).toThrow("valid JSON");
	});

	it("reads loopback fields nested under env in managed-stack status", () => {
		// Given
		const managedStackStatus = JSON.stringify({
			runtime: "native",
			endpoints: { "rest.http": { url: "http://127.0.0.1:55321" } },
			env: {
				API_URL: "http://127.0.0.1:55321",
				DB_URL: "postgresql://postgres:synthetic@127.0.0.1:55322/postgres",
				ANON_KEY: "synthetic-anon",
				SERVICE_ROLE_KEY: "synthetic-service-role",
			},
		});

		// When
		const parsed = parseLocalSupabaseStatus(managedStackStatus);

		// Then
		expect(parsed.apiUrl.port).toBe("55321");
		expect(parsed.databaseUrl?.port).toBe("55322");
		expect(parsed.anonKey).toBe("synthetic-anon");
		expect(parsed.serviceRoleKey).toBe("synthetic-service-role");
	});

	it.each([
		{
			name: "API",
			API_URL: "https://project.example.invalid",
			DB_URL: "postgresql://postgres:synthetic@127.0.0.1:55322/postgres",
			message: "API hostname must be an exact loopback host",
		},
		{
			name: "database",
			API_URL: "http://127.0.0.1:55321",
			DB_URL: "postgresql://postgres:synthetic@db.example.invalid:5432/postgres",
			message: "database hostname must be an exact loopback host",
		},
	])("rejects a non-loopback $name URL nested under env", (hostCase) => {
		// Given
		const status = JSON.stringify({
			env: {
				API_URL: hostCase.API_URL,
				DB_URL: hostCase.DB_URL,
				ANON_KEY: "synthetic-anon",
				SERVICE_ROLE_KEY: "synthetic-service-role",
			},
		});

		// When
		const parse = (): void => {
			parseLocalSupabaseStatus(status);
		};

		// Then
		expect(parse).toThrow(LocalStatusError);
		expect(parse).toThrow(hostCase.message);
	});

	it("rejects status JSON with missing local fields", () => {
		// Given
		const incompleteStatus = JSON.stringify({
			API_URL: "http://127.0.0.1:54321",
		});

		// When
		const parse = (): void => {
			parseLocalSupabaseStatus(incompleteStatus);
		};

		// Then
		expect(parse).toThrow(LocalStatusError);
		expect(parse).toThrow("missing required local fields");
	});

	it("rejects a status JSON value with an unsupported shape", () => {
		// Given
		const unsupportedStatus = JSON.stringify(["local"]);

		// When
		const parse = (): void => {
			parseLocalSupabaseStatus(unsupportedStatus);
		};

		// Then
		expect(parse).toThrow(LocalStatusError);
		expect(parse).toThrow("unsupported shape");
	});
});
