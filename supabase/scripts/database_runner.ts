import { lstatSync, readFileSync, readdirSync } from "node:fs";
import { join } from "node:path";

// Only allow small counters, booleans and the catalog policy arrays. Never
// echo arbitrary SQL values, row contents or psql errors into a public log.
function comparison(value: string): string {
	if (/^(?:-?\d{1,5}|true|false|NULL|\{\})$/.test(value)) return value;
	if (/^\{"?(?:profiles?_|trips?_|claim_|command_|metadata_|settlement_|schedule_|shopping_)/.test(value)
		&& /:(?:SELECT|INSERT|UPDATE|DELETE):/.test(value)
		&& /^[a-zA-Z_0-9{}",. :()='<>*\[\]]+$/.test(value)
		&& !/(?:secret|token|password|email|key|\d{9})/i.test(value)) return value;
	return "[redacted]";
}

// psql also prints setup results. Count only numbered TAP assertions, including
// failures, so a bad assertion cannot hide a later failure or a short plan.
export function tapFailure(output: string): string | undefined {
	const errors: string[] = [];
	let planned = 0;
	let ran = 0;
	let failed = false;
	for (const raw of output.split("\n")) {
		const line = raw.trim();
		if (/^Bail out!/i.test(line)) {
			errors.push("Bail out! SQL test aborted");
		} else if (line.startsWith("1..")) {
			if (planned || !/^1\.\.[1-9]\d*$/.test(line)) errors.push("invalid plan");
			else planned = Number(line.slice(3));
		} else if (/^(?:not )?ok\b/i.test(line)) {
			const match = /^(not )?ok (\d+)(?:\s|$)/i.exec(line);
			ran++;
			if (!match || Number(match[2]) !== ran || /#\s*(?:skip|todo)\b/i.test(line)) {
				errors.push(`unexpected result at ${ran}`);
			}
			failed = /^not ok/i.test(line);
			if (failed) errors.push(/^not ok \d+ - [a-zA-Z0-9 ,.()_-]+$/.test(line) ? line : `not ok ${ran}`);
		} else if (failed) {
			const diagnostic = /^#\s*(have|want|got|expected):\s*(.*)$/i.exec(line);
			if (diagnostic) errors.push(`# ${diagnostic[1]}: ${comparison(diagnostic[2] ?? "")}`);
		}
	}
	if (!planned || ran !== planned) errors.push(`planned ${planned}, ran ${ran}`);
	return errors.length ? errors.join("\n") : undefined;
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
	"left_behind_rows_test.sql",
	"lifecycle_service_ports_test.sql",
	"photo_cleanup_test.sql",
	"policy_boundaries_test.sql",
	"push_events_test.sql",
	"push_settlement_test.sql",
	"push_texts_test.sql",
	"receipt_expense_delete_test.sql",
	"release_authorization_rls_test.sql",
	"removed_member_invite_test.sql",
	"send_push_security_test.sql",
	"trip_invite_preview_test.sql",
	"trip_indexes_test.sql",
	"trip_member_consent_test.sql",
];

export function runDatabaseTests(repo: string, query: (sql: string) => string) {
	const dir = join(repo, "supabase/tests/database");
	const files = readdirSync(dir, { recursive: true }).filter((file) => file.endsWith(".sql")).sort();
	return databaseFailures(baseline, files, (file) => {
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
		// A description must be a literal in the checked-in SQL file, not row data.
		return output.replace(/^(not ok \d+) - (.*)$/gim, (line, id, label) =>
			sql.includes(`'${label}'`) ? line : id);
	});
}
