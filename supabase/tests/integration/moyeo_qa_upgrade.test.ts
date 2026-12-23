import { expect, it, onTestFinished } from "bun:test";
import { readdirSync, readFileSync, rmSync } from "node:fs";
import { join } from "node:path";
import { stageQaWorkspace } from "../../scripts/moyeo_qa";
import { LOCAL_SUPABASE_WORKDIR_ENV } from "./local_supabase_status";

async function stage(mode: "before" | "current") {
	const { workdir } = await stageQaWorkspace("33", mode);
	onTestFinished(() => {
		rmSync(workdir, { recursive: true });
		rmSync(`${workdir}.owner`);
	});
	return workdir;
}

it("stages exactly the tracked pre-settlement SQL before the first server start", async () => {
	const workdir = await stage("before");
	const target = join(workdir, "supabase/migrations");
	const tracked = Bun.spawnSync(["git", "ls-files", "supabase/migrations/*.sql"], {
		env: process.env, stdin: "ignore", timeout: 5000,
	});
	expect(tracked.exitCode).toBe(0);
	const files = tracked.stdout.toString().trim().split("\n")
		.map((path) => path.slice("supabase/migrations/".length))
		.filter((name) => name.slice(0, 12) < "202612210001").sort();
	expect(files.at(-1)).toMatch(/^202609150002_/);
	expect(readdirSync(target).sort()).toEqual(files);
	for (const file of files) {
		expect(readFileSync(join(target, file))).toEqual(readFileSync(join("supabase/migrations", file)));
	}
});

it("refuses normal owners and foreign paths before consulting a server", async () => {
	const normal = await stage("current");
	for (const [dir, reason] of [[normal, "upgrade_owner_required"], ["/tmp", "foreign_workdir"]] as const) {
		const result = Bun.spawnSync([process.execPath, "--no-env-file", "./supabase/scripts/moyeo_qa.ts", "apply-pending"], {
			env: { ...process.env, [LOCAL_SUPABASE_WORKDIR_ENV]: dir },
			stdin: "ignore", stdout: "pipe", stderr: "pipe", timeout: 10000,
		});
		expect(result.exitCode).toBe(1);
		expect(result.stdout.byteLength).toBe(0);
		expect(result.stderr.toString().trim()).toBe(`moyeo_qa: ${reason}`);
	}
});
