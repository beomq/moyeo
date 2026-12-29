import { expect, it } from "bun:test";
import { databaseFailures, tapFailure } from "../scripts/database_runner";

it("accepts only a complete, passing plan despite non-TAP query output", () => {
	expect(tapFailure("1..2\nfixture-id\nok 1 - first\nok 2 - second")).toBeUndefined();
});

it.each([
	"", "ok 1", "1..0", "1..1\nnot ok 1", "1..1\nok 1\nnot ok 2",
	"1..2\nok 1", "1..1\nok 1\nok 2", "1..2\nok 1\nok 1", "1..1\n1..1\nok 1",
	"1..1\nok 1 # SKIP", "1..1\nok 1\nBail out! stopped",
])("rejects an incomplete or failed TAP stream: %j", (output) => {
	expect(tapFailure(output)).toBeDefined();
});

it("reports missing files and still checks every available SQL file", () => {
	const seen: string[] = [];
	const failures = databaseFailures(["missing.sql", "failed.sql"], ["failed.sql", "new.sql"], (file) => {
		seen.push(file);
		return file === "failed.sql" ? "1..1\nnot ok 1 - denied" : "1..1\nok 1";
	});
	expect(seen).toEqual(["failed.sql", "new.sql"]);
	expect(failures).toEqual(["missing.sql: missing", "failed.sql: not ok 1 - denied"]);
});

it("reports every failure, preserving only safe comparison values", () => {
	const result = tapFailure([
		"1..3", "not ok 1 - wrong count", "#         have: 4", "#         want: 5",
		"ok 2 - other", "not ok 3 - secret@example.invalid", "# have: private-token",
		"# want: https://example.invalid/path", "# unrelated: private",
	].join("\n"));
	expect(result).toBe("not ok 1 - wrong count\n# have: 4\n# want: 5\nnot ok 3\n# have: [redacted]\n# want: [redacted]");
});

it("retains the policy difference and a truncated plan together", () => {
	const policies = '{"profiles_read_self:SELECT:authenticated:(id = auth.uid()):"}';
	const result = tapFailure(`1..2\nnot ok 1 - policy\n# have: ${policies}\n# want: {}`);
	expect(result).toBe(`not ok 1 - policy\n# have: ${policies}\n# want: {}\nplanned 2, ran 1`);
});
