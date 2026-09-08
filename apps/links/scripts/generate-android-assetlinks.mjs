import { mkdir, rename, rm, writeFile } from "node:fs/promises";
import { dirname, resolve } from "node:path";

export function normalizeSha256(value) {
  if (typeof value !== "string") return null;
  const compact = value.trim().replaceAll(":", "");
  if (!/^[0-9A-Fa-f]{64}$/.test(compact)) return null;
  return compact.toUpperCase().match(/.{2}/g).join(":");
}

export function androidAssetLinks(sha256) {
  const fingerprint = normalizeSha256(sha256);
  if (!fingerprint) {
    throw new Error("A verified Play App Signing SHA-256 fingerprint is required");
  }
  return [
    {
      relation: ["delegate_permission/common.handle_all_urls"],
      target: {
        namespace: "android_app",
        package_name: "com.beomseok.moyeo",
        sha256_cert_fingerprints: [fingerprint],
      },
    },
  ];
}

function option(name) {
  const index = process.argv.indexOf(name);
  return index === -1 ? null : process.argv[index + 1] ?? null;
}

export async function generateAndroidAssetLinks({ sha256, outputFile }) {
  const document = androidAssetLinks(sha256);
  const output = resolve(outputFile);
  const temporary = `${output}.tmp`;
  await mkdir(dirname(output), { recursive: true });
  await rm(temporary, { force: true });
  await writeFile(temporary, `${JSON.stringify(document, null, 2)}\n`);
  await rename(temporary, output);
}

if (import.meta.main) {
  const outputFile = option("--output") ?? ".well-known/assetlinks.json";
  try {
    await generateAndroidAssetLinks({
      sha256: option("--android-sha256"),
      outputFile,
    });
    console.log(`Android asset links generated at ${resolve(outputFile)}`);
  } catch (error) {
    console.error(error.message);
    process.exitCode = 1;
  }
}
