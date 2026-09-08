import { describe, expect, test } from "bun:test";
import { mkdtemp, readFile, rm } from "node:fs/promises";
import { tmpdir } from "node:os";
import { join } from "node:path";
import {
  APPLE_ASSOCIATION,
  generateAppleAssociation,
} from "../scripts/generate-apple-association.mjs";
import {
  androidAssetLinks,
  generateAndroidAssetLinks,
  normalizeSha256,
} from "../scripts/generate-android-assetlinks.mjs";

const compactFingerprint = "0123456789abcdef".repeat(4);
const fingerprint = compactFingerprint.toUpperCase().match(/.{2}/g).join(":");
const productionFingerprint = "42:EE:47:D0:41:54:A8:40:C9:6D:3A:06:10:47:40:0E:F8:EE:03:F4:C8:A7:83:66:36:BD:64:FB:92:EF:33:63";

describe("independent association deployment artifacts", () => {
  test("the shipped iOS association uses the verified application identity", async () => {
    const shipped = JSON.parse(await readFile(new URL("../.well-known/apple-app-site-association", import.meta.url), "utf8"));
    expect(shipped).toEqual(APPLE_ASSOCIATION);
    expect(shipped.applinks.details[0].appID).toBe("Q4E6NKD9VN.com.beomseok.moyeo");
    expect(shipped.applinks.details[0].paths).toContain("/invite/*");
  });

  test("generates the iOS file without an Android input", async () => {
    const root = await mkdtemp(join(tmpdir(), "moyeo-apple-"));
    const output = join(root, ".well-known", "apple-app-site-association");
    try {
      await generateAppleAssociation(output);
      expect(JSON.parse(await readFile(output, "utf8"))).toEqual(APPLE_ASSOCIATION);
    } finally {
      await rm(root, { recursive: true, force: true });
    }
  });

  test("normalizes only complete SHA-256 fingerprints", () => {
    expect(normalizeSha256(compactFingerprint)).toBe(fingerprint);
    expect(normalizeSha256(fingerprint.toLowerCase())).toBe(fingerprint);
    expect(normalizeSha256("AA:BB")).toBeNull();
    expect(normalizeSha256("z".repeat(64))).toBeNull();
  });

  test("keeps Android generation blocked on a missing fingerprint", () => {
    expect(() => androidAssetLinks(undefined)).toThrow();
    expect(() => androidAssetLinks("00:11")).toThrow();
  });

  test("the shipped Android association uses the supplied Play App Signing identity", async () => {
    const shipped = JSON.parse(await readFile(new URL("../.well-known/assetlinks.json", import.meta.url), "utf8"));
    expect(shipped).toEqual(androidAssetLinks(productionFingerprint));
    expect(shipped[0].target.package_name).toBe("com.beomseok.moyeo");
    expect(shipped[0].target.sha256_cert_fingerprints).toEqual([productionFingerprint]);
  });

  test("generates Android asset links without rewriting the iOS file", async () => {
    const root = await mkdtemp(join(tmpdir(), "moyeo-android-"));
    const output = join(root, ".well-known", "assetlinks.json");
    try {
      await generateAndroidAssetLinks({ sha256: fingerprint, outputFile: output });
      const android = JSON.parse(await readFile(output, "utf8"));
      expect(android[0].target.package_name).toBe("com.beomseok.moyeo");
      expect(android[0].target.sha256_cert_fingerprints).toEqual([fingerprint]);
    } finally {
      await rm(root, { recursive: true, force: true });
    }
  });
});
