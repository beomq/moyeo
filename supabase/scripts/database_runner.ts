import { existsSync, lstatSync, readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";

// psql also prints results of setup queries such as set_config(). Only the
// numbered pgTAP lines count, and an exit code of zero alone is insufficient.
export function tapFailure(output: string): string | undefined {
	let planned = 0;
	let passed = 0;
	for (const raw of output.split("\n")) {
		const line = raw.trim();
		if (/^(?:not ok\b|Bail out!)/i.test(line)) return line;
		if (line.startsWith("1..")) {
			if (planned || !/^1\.\.[1-9]\d*$/.test(line)) return `invalid plan: ${line}`;
			planned = Number(line.slice(3));
		}
		if (/^ok\b/.test(line)) {
			const match = /^ok (\d+)(?:\s|$)/.exec(line);
			if (!match || Number(match[1]) !== passed + 1 || /#\s*(?:skip|todo)\b/i.test(line)) {
				return `unexpected result: ${line}`;
			}
			passed++;
		}
	}
	if (!planned || passed !== planned) return `planned ${planned}, ran ${passed}`;
}

export function databaseFailures(
	required: readonly string[],
	files: readonly string[],
	run: (file: string) => string,
) {
	const failures = required.filter((file) => !files.includes(file)).map((file) => `${file}: missing`);
	for (const file of files) {
		const failure = tapFailure(run(file));
		if (failure) failures.push(`${file}: ${failure}`);
	}
	return failures;
}

// Keep a floor independent of discovery: deleting a file in a commit must
// fail too. Newly added suites run immediately, even before joining the list.
const baseline = [
	"expense_authorization_primitives_test.sql",
	"expense_privacy_classifier_edges_test.sql",
	"expense_privacy_contract_test.sql",
	"expense_privacy_rls_test.sql",
	"google_places_quota_test.sql",
	"invite_authorization_test.sql",
	"lifecycle_service_ports_test.sql",
	"release_authorization_rls_test.sql",
	"send_push_security_test.sql",
];

export function runDatabaseTests(repo: string, query: (sql: string) => string) {
	const dir = join(repo, "supabase/tests/database");
	const required = [...baseline];
	if (existsSync(join(repo, "supabase/migrations/202612290001_trip_invite_preview.sql"))) {
		required.push("trip_invite_preview_test.sql");
	}
	const files = readdirSync(dir, { recursive: true }).filter((file) => file.endsWith(".sql")).sort();
	return databaseFailures(required, files, (file) => {
		const path = join(dir, file);
		if (!lstatSync(path).isFile()) return "Bail out! expected a regular file";
		const sql = readFileSync(path, "utf8").trim();
		if (!/^begin;/i.test(sql) || !/rollback;$/i.test(sql)) {
			return "Bail out! expected a transaction ending in rollback";
		}
		// Each psql session rolls back pgTAP along with the test's fixtures.
		const output = query(sql.replace(/^begin;/i, `begin;
			create extension if not exists pgtap with schema extensions;
			set local search_path = public, extensions;`));
		console.error(`pgTAP ${file}: ${output.match(/^1\.\.\d+$/m)?.[0] ?? "no plan"}`);
		return output;
	});
}
