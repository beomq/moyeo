import { mkdir, rename, rm, writeFile } from "node:fs/promises";
import { dirname, resolve } from "node:path";

export const APPLE_ASSOCIATION = Object.freeze({
  applinks: {
    apps: [],
    details: [
      {
        appID: "Q4E6NKD9VN.com.beomseok.moyeo",
        paths: ["/invite/*", "/trips/invite/*"],
      },
    ],
  },
});

function option(name) {
  const index = process.argv.indexOf(name);
  return index === -1 ? null : process.argv[index + 1] ?? null;
}

export async function generateAppleAssociation(outputFile) {
  const output = resolve(outputFile);
  const temporary = `${output}.tmp`;
  await mkdir(dirname(output), { recursive: true });
  await rm(temporary, { force: true });
  await writeFile(temporary, `${JSON.stringify(APPLE_ASSOCIATION, null, 2)}\n`);
  await rename(temporary, output);
}

if (import.meta.main) {
  const output = option("--output") ?? ".well-known/apple-app-site-association";
  await generateAppleAssociation(output);
  console.log(`Apple association generated at ${resolve(output)}`);
}
