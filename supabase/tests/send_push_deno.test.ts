import { expect, it } from "bun:test";

it("send-push passes its own tests in the runtime it is deployed to", () => {
	const result = Bun.spawnSync(
		[
			"deno",
			"test",
			"--allow-env",
			"supabase/tests/deno/send_push_authorizer.deno.ts",
			"supabase/tests/deno/send_push_handler.deno.ts",
			"supabase/tests/deno/send_push_delivery.deno.ts",
		],
		{
			cwd: decodeURIComponent(new URL("../..", import.meta.url).pathname),
			env: { ...process.env, NO_COLOR: "1" },
			stdout: "pipe",
			stderr: "pipe",
		},
	);
	const output = result.stdout.toString();
	expect(output).toContain("12 passed | 0 failed");
	expect(result.exitCode).toBe(0);
}, 60_000);
