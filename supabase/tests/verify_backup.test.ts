import { expect, it, onTestFinished } from "bun:test";
import { mkdirSync, mkdtempSync, readdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";

const script = join(import.meta.dir, "../scripts/verify_backup.sh");

// A stand-in CLI that refuses the first starts, and a psql that answers every
// count with the two rows of the dump. Both write down the ports they got.
function rehearse(refusedStarts: number) {
	const root = mkdtempSync(join(tmpdir(), "verify-backup-"));
	onTestFinished(() => rmSync(root, { recursive: true, force: true }));
	const [bin, backup, temp] = ["bin", "backup", "tmp"].map((name) => join(root, name));
	for (const dir of [bin, backup, temp]) mkdirSync(dir);
	writeFileSync(join(backup, "roles.sql"), "");
	writeFileSync(join(backup, "schema.sql"), "");
	writeFileSync(join(backup, "data.sql"), "COPY public.trips (id) FROM stdin;\n1\n2\n\\.\n");
	writeFileSync(join(bin, "supabase"), `#!/usr/bin/env bash
while [ $# -gt 0 ]; do [ "$1" = --workdir ] && dir="$2"; [ -z "\${action:-}" ] && action="$1"; shift; done
echo "$action $dir" >> "${root}/calls"
[ "$action" = start ] || exit 0
echo $(sed -n 's/^.*port = //p' "$dir/supabase/config.toml") >> "${root}/starts"
[ "$(wc -l < "${root}/starts")" -gt ${refusedStarts} ] || { echo "address already in use" >&2; exit 1; }
`, { mode: 0o755 });
	writeFileSync(join(bin, "psql"), `#!/usr/bin/env bash
echo "$PGPORT" >> "${root}/psql"
case "$*" in *"select count"*) echo 2 ;; esac
`, { mode: 0o755 });
	const run = Bun.spawnSync([script, backup], {
		env: { ...process.env, PATH: `${bin}:${process.env.PATH}`, TMPDIR: temp },
		stdin: "ignore", stdout: "pipe", stderr: "pipe",
	});
	const lines = (name: string) => readFileSync(join(root, name), "utf8").trim().split("\n");
	const calls = lines("calls").map((line) => line.split(" "));
	const dirs = (action: string) => calls.filter(([name]) => name === action).map(([, dir]) => dir);
	return {
		exitCode: run.exitCode, stdout: run.stdout.toString(), stderr: run.stderr.toString(),
		starts: lines("starts").map((line) => line.split(" ").map(Number)),
		psqlPorts: run.exitCode === 0 ? [...new Set(lines("psql").map(Number))] : [],
		started: dirs("start"), destroyed: dirs("stack"), leftovers: readdirSync(temp),
	};
}

it("restores on three ports the system named as free", () => {
	const first = rehearse(0);
	const second = rehearse(0);
	expect([first.exitCode, first.stdout]).toEqual([0, "restored 1 tables, 2 rows\n"]);
	expect(first.starts).toHaveLength(1);
	expect(new Set(first.starts[0]).size).toBe(3);
	expect(first.psqlPorts).toEqual([first.starts[0][1]]);
	expect(second.starts[0]).not.toEqual(first.starts[0]);
	expect(first.leftovers).toEqual([]);
});

it("starts over on other ports when one was taken in between", () => {
	const run = rehearse(2);
	expect([run.exitCode, run.stdout]).toEqual([0, "restored 1 tables, 2 rows\n"]);
	expect(run.starts).toHaveLength(3);
	expect(new Set(run.starts.map(String)).size).toBe(3);
	expect(run.psqlPorts).toEqual([run.starts[2][1]]);
	expect(run.stderr).toContain("address already in use");
	expect(run.destroyed).toEqual(run.started);
});

it("gives up after three starts and still cleans up", () => {
	const run = rehearse(9);
	expect(run.exitCode).toBe(1);
	expect(run.starts).toHaveLength(3);
	expect(run.destroyed).toEqual(run.started);
	expect(run.leftovers).toEqual([]);
});
