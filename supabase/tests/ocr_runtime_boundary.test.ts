import { existsSync, readFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { describe, expect, it } from "bun:test";

const denoAdapterTestPath = fileURLToPath(
	new URL("./deno/ocr_adapter_runtime.deno.ts", import.meta.url),
);
const projectRoot = fileURLToPath(new URL("../../", import.meta.url));

describe("Todo 8 OCR test runtime boundary", () => {
	it("keeps the Deno adapter test out of Bun discovery and executes it via Deno", () => {
		expect(denoAdapterTestPath.endsWith(".deno.ts")).toBe(true);
		expect(existsSync(denoAdapterTestPath)).toBe(true);
		expect(readFileSync(denoAdapterTestPath, "utf8")).toContain("Deno.test");

		const result = Bun.spawnSync(
			["deno", "test", "--allow-env", denoAdapterTestPath],
			{ cwd: projectRoot, stdout: "pipe", stderr: "pipe" },
		);
		const output = new TextDecoder().decode(result.stdout);
		expect(result.exitCode).toBe(0);
		expect(output).toContain("2 passed");
	});
});
