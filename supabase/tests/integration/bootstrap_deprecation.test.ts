import { describe, expect, it } from "bun:test";
import { resolve } from "node:path";
import { runLocalSql } from "./local_database_support";

function executableSql(sql: string): string {
	return sql
		.split("\n")
		.filter((line) => !line.trimStart().startsWith("--"))
		.join("\n")
		.trimStart();
}

function firstSqlStatement(sql: string): string {
	const dollarQuoted = sql.match(/^do\s+(\$[A-Za-z_]*\$)[\s\S]*?\1\s*;/i)?.[0];
	if (dollarQuoted !== undefined) {
		return dollarQuoted;
	}
	const terminator = sql.indexOf(";");
	return terminator === -1 ? sql : sql.slice(0, terminator + 1);
}

describe("Todo 7 migration-only bootstrap", () => {
	it("executes an immediately reachable failing setup guard in an isolated transaction", async () => {
		// Given
		const setupPath = resolve(import.meta.dir, "../../setup_supabase.sql");
		const setup = executableSql(await Bun.file(setupPath).text());
		const firstStatement = firstSqlStatement(setup);

		// When
		const execution = runLocalSql(`begin;\n${firstStatement}\nrollback;`);

		// Then
		expect(
			/^do\s+(\$[A-Za-z_]*\$)[\s\S]*?raise\s+exception[\s\S]*?\1\s*;/i.test(
				firstStatement,
			),
		).toBeTrue();
		expect(execution.succeeded).toBeFalse();
	});

	it("documents migrations as the sole Supabase bootstrap", async () => {
		// Given
		const readmePath = resolve(import.meta.dir, "../../../README.md");

		// When
		const documentation = await Bun.file(readmePath).text();

		// Then
		expect(documentation).toMatch(/supabase\/migrations/i);
		expect(documentation).not.toMatch(/setup_supabase\.sql/i);
	});
});
