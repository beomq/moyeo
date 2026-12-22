import { expect, it, onTestFinished } from "bun:test";
import { lstatSync, readFileSync, realpathSync, rmSync } from "node:fs";
import { dirname, join } from "node:path";
import { z } from "zod";
import { stageQaWorkspace, withOwnedStack } from "../../scripts/moyeo_qa";
import { LOCAL_SUPABASE_WORKDIR_ENV, readLocalSupabaseStatus } from "./local_supabase_status";
import { nativeDefines } from "./moyeo_native_config";

it("rejects browser and remote targets, server keys, malformed and cross-run credentials", () => {
	const stack = {
		run: "abcdef123456789012345678", apiUrl: new URL("http://127.0.0.1:56321"),
		dbPort: 56322, anonKey: "sb_publishable_synthetic",
	};
	const user = (role: string) => ({
		id: crypto.randomUUID(), credentials: {
			email: `qa-${role}-abcdef-${crypto.randomUUID()}@example.invalid`,
			password: `${crypto.randomUUID()}Aa1!`,
		},
	});
	const users = { owner: user("owner"), editor: user("editor"), viewer: user("viewer") };
	const text = JSON.stringify({ version: 1, users });
	expect(nativeDefines(stack, text, "owner")?.MOYEO_LOCAL_TEST_EMAIL === users.owner.credentials.email).toBe(true);
	for (const target of ["http://localhost:56321", "http://127.0.0.1:54321", "https://example.invalid",
		"http://127.0.0.1:56321/auth", "http://127.0.0.1:56321/?next=remote"]) {
		expect(nativeDefines({ ...stack, apiUrl: new URL(target) }, text, "owner")).toBeUndefined();
	}
	const jwt = (claims: string) => `e30.${Buffer.from(claims).toString("base64url")}.YQ`;
	for (const anonKey of ["sb_secret_synthetic", jwt('{"role":"service_role"}'),
		jwt('{"role":"authenticated","role":"anon"}')]) {
		expect(nativeDefines({ ...stack, anonKey }, text, "owner")).toBeUndefined();
	}
	expect(nativeDefines({ ...stack, dbPort: 54322 }, text, "owner")).toBeUndefined();
	expect(nativeDefines({ ...stack, run: "bbbbbb" }, text, "owner")).toBeUndefined();
	expect(nativeDefines(stack, text.replace("qa-owner-", "qa-editor-"), "owner")).toBeUndefined();
	expect(() => nativeDefines(stack, "{", "owner")).toThrow();
	expect(() => nativeDefines(stack, text.replace("Aa1!", "bad"), "owner")).toThrow();
});

function cli(workdir: string, ...args: string[]) {
	return Bun.spawnSync([process.execPath, "--no-env-file", "./supabase/scripts/moyeo_qa.ts", ...args], {
		env: { ...process.env, [LOCAL_SUPABASE_WORKDIR_ENV]: workdir,
			NEXT_PUBLIC_SUPABASE_URL: "https://example.invalid", MOYEO_LOCAL_TEST_PASSWORD: "ignored" },
		stdin: "ignore", stdout: "pipe", stderr: "pipe", timeout: 15_000,
	});
}

it("native-config refuses numeric lanes before querying any stack", async () => {
	const { workdir } = await stageQaWorkspace("20");
	onTestFinished(() => {
		rmSync(workdir, { recursive: true });
		rmSync(`${workdir}.owner`);
	});
	const result = cli(workdir, "native-config");
	expect(result.exitCode).toBe(1);
	expect(result.stdout.byteLength).toBe(0);
	expect(result.stderr.toString().trim()).toBe("moyeo_qa: native_lane_required");
});

it("native-config rejects arbitrary accounts and overrides before consulting status", () => {
	for (const args of [["--actor"], ["--actor", "outsider"], ["--actor", "x@example.invalid"],
		["--actor", "owner", "--actor", "editor"], ["--url", "http://localhost:56321"]]) {
		const result = cli("/tmp", "native-config", ...args);
		expect(result.exitCode).toBe(1);
		expect(result.stdout.byteLength).toBe(0);
		expect(result.stderr.toString().trim()).toBe("moyeo_qa: invalid_native_actor");
	}
});

const prepared = Bun.env[LOCAL_SUPABASE_WORKDIR_ENV];
if (prepared?.includes("-native-")) {
	it("native-config issues separate private Flutter defines and authenticates only the selected actor", async () => {
		expect(cli(prepared, "verify-owner").exitCode).toBe(0);
		const stack = withOwnedStack(prepared, readLocalSupabaseStatus, (owned) => owned);
		const origin = "http://127.0.0.1:56321";
		expect(stack.apiUrl.origin === origin && stack.dbPort === 56322).toBe(true);
		const fixture = z.object({ users: z.record(z.string(), z.object({ id: z.uuid() })) })
			.parse(JSON.parse(readFileSync(join(prepared, "qa-fixture.json"), "utf8")));
		const paths = new Set<string>();
		for (const actor of ["owner", "editor", "viewer", "owner"]) {
			const result = cli(prepared, "native-config", ...(paths.size ? ["--actor", actor] : []));
			expect(result.exitCode).toBe(0);
			expect(result.stderr.byteLength).toBe(0);
			const path = result.stdout.toString().trim();
			expect(result.stdout.toString() === `${path}\n` && dirname(path) === prepared &&
				path.endsWith(".json") && !paths.has(path)).toBe(true);
			paths.add(path);
			const file = lstatSync(path);
			expect(file.isFile() && file.nlink === 1 && file.uid === process.getuid?.() &&
				(file.mode & 0o777) === 0o600 && dirname(realpathSync(path)) === realpathSync(prepared)).toBe(true);
			const text = readFileSync(path, "utf8");
			expect(text.includes(stack.serviceRoleKey)).toBe(false);
			const config = z.strictObject({
				NEXT_PUBLIC_SUPABASE_URL: z.literal(origin),
				NEXT_PUBLIC_SUPABASE_ANON_KEY: z.literal(stack.anonKey),
				MOYEO_NATIVE_SCHEME: z.literal("com.beomseok.moyeo"),
				MOYEO_LOCAL_TEST_EMAIL: z.string(), MOYEO_LOCAL_TEST_PASSWORD: z.string(),
			}).safeParse(JSON.parse(text));
			if (!config.success) throw new Error("unsafe Flutter defines");
			const response = await fetch(`${origin}/auth/v1/token?grant_type=password`, {
				method: "POST", redirect: "error", signal: AbortSignal.timeout(5_000),
				headers: { apikey: config.data.NEXT_PUBLIC_SUPABASE_ANON_KEY, "Content-Type": "application/json" },
				body: JSON.stringify({
					email: config.data.MOYEO_LOCAL_TEST_EMAIL, password: config.data.MOYEO_LOCAL_TEST_PASSWORD,
				}),
			});
			expect(response.status).toBe(200);
			const session = z.object({ user: z.object({ id: z.uuid() }) }).safeParse(await response.json());
			expect(session.success && session.data.user.id === fixture.users[actor]?.id).toBe(true);
		}
	});
}
