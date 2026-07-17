import { describe, expect, it } from "bun:test";
import {
	parseMigrationOptions,
	ReceiptMigrationConfigError,
	runReceiptObjectMigration,
	type MigrationClientFactory,
} from "../scripts/migrate_private_receipt_objects";

const canonicalAuthorities = [
	"http://127.0.0.1",
	"http://127.0.0.1:54321",
	"http://127.0.0.1:65535",
	"http://localhost",
	"http://localhost:54321",
	"http://localhost:80/",
] as const;

const hostileAuthorities = [
	"http://operator@127.0.0.1:54321",
	"http://operator:password@localhost:54321",
	"http://2130706433:54321",
	"http://0x7f000001:54321",
	"http://0177.0.0.1:54321",
	"http://127.1:54321",
	"http://127.0.0.1.:54321",
	"http://localhost.:54321",
	"http://LOCALHOST:54321",
	"http://127.0.0.1.evil:54321",
	"http://localhost.evil:54321",
	"http://%31%32%37.0.0.1:54321",
	"http://127.0.0.1%2e:54321",
	"http://127.0.0.1@localhost:54321",
	"http://[::1]:54321",
	"http:///",
	"http://",
	"",
	"http://localhost:",
	"http://localhost:0",
	"http://localhost:00080",
	"http://localhost:65536",
	"http://localhost:+1",
	"https://localhost:54321",
	"HTTP://localhost:54321",
	"file://localhost",
	"http://localhost:54321/not-an-origin",
	"http://localhost:54321?not-an-origin",
] as const;

function environment(
	supabaseUrl: string,
): Readonly<Record<string, string | undefined>> {
	return {
		SUPABASE_URL: supabaseUrl,
		SUPABASE_SERVICE_ROLE_KEY: "redacted-test-key",
	};
}

function configErrorCode(supabaseUrl: string): string | null {
	try {
		parseMigrationOptions([], environment(supabaseUrl));
		return null;
	} catch (error) {
		if (error instanceof ReceiptMigrationConfigError) return error.code;
		throw error;
	}
}

describe("Todo 8 receipt migration authority boundary", () => {
	it("accepts only canonical loopback authorities", () => {
		for (const authority of canonicalAuthorities) {
			expect(parseMigrationOptions([], environment(authority))).toEqual({
				dryRun: true,
				limit: 100,
			});
		}
	});

	it("rejects hostile, normalized, and non-origin authorities", () => {
		for (const authority of hostileAuthorities) {
			expect(configErrorCode(authority)).toBe("loopback_required");
		}
	});

	it("aborts hostile configuration before the first client or report side effect", async () => {
		let clientFactoryCalls = 0;
		let reportCalls = 0;
		const clientFactory: MigrationClientFactory = () => {
			clientFactoryCalls += 1;
			throw new Error("client_factory_called");
		};

		for (const authority of hostileAuthorities) {
			try {
				await runReceiptObjectMigration({
					argumentsList: [],
					environment: environment(authority),
					clientFactory,
					report: () => {
						reportCalls += 1;
					},
				});
				expect.unreachable();
			} catch (error) {
				expect(error).toBeInstanceOf(ReceiptMigrationConfigError);
				if (error instanceof ReceiptMigrationConfigError)
					expect(error.code).toBe("loopback_required");
			}
		}

		expect(clientFactoryCalls).toBe(0);
		expect(reportCalls).toBe(0);
	});

	it("reaches only the injected client factory for canonical authority controls", async () => {
		let clientFactoryCalls = 0;
		const clientFactory: MigrationClientFactory = () => {
			clientFactoryCalls += 1;
			throw new Error("test_client_factory_stop");
		};

		for (const authority of canonicalAuthorities) {
			await expect(
				runReceiptObjectMigration({
					argumentsList: [],
					environment: environment(authority),
					clientFactory,
					report: () => undefined,
				}),
			).rejects.toThrow("test_client_factory_stop");
		}

		expect(clientFactoryCalls).toBe(canonicalAuthorities.length);
	});
});
