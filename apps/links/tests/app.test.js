import { describe, expect, test } from "bun:test";
import {
  buildNativeInviteUrl,
  canonicalInviteUrl,
  copyInviteCode,
  detectPlatform,
  getStoreDestination,
  getStoreDestinations,
  isValidInviteToken,
  resolveInviteToken,
} from "../assets/app.js";
import "../config.js";

const token = "AbCdEfGhIjKlMnOpQrSt_1";
const deploymentConfig = globalThis.MOYEO_LINK_CONFIG;

describe("invite token contract", () => {
  test("accepts exactly 22 URL-safe characters", () => {
    expect(isValidInviteToken(token)).toBe(true);
    expect(isValidInviteToken("short")).toBe(false);
    expect(isValidInviteToken("AbCdEfGhIjKlMnOpQrSt+1")).toBe(false);
    expect(isValidInviteToken(`${token}x`)).toBe(false);
  });

  test("resolves the canonical query URL", () => {
    expect(resolveInviteToken(`https://moyeo-invite.pages.dev/invite/?token=${token}`)).toBe(token);
    expect(resolveInviteToken(`https://moyeo-invite.pages.dev/invite?token=${token}`)).toBe(token);
  });

  test("resolves legacy HTTPS path shapes for the Pages 404 bridge", () => {
    expect(resolveInviteToken(`https://moyeo-invite.pages.dev/trips/invite/${token}`)).toBe(token);
    expect(resolveInviteToken(`https://moyeo-invite.pages.dev/invite/${token}`)).toBe(token);
  });

  test("rejects malformed, duplicated, or misplaced query tokens", () => {
    expect(resolveInviteToken(`https://moyeo-invite.pages.dev/invite/?token=short`)).toBeNull();
    expect(resolveInviteToken(`https://moyeo-invite.pages.dev/invite/?token=${token}&token=${token}`)).toBeNull();
    expect(resolveInviteToken(`https://moyeo-invite.pages.dev/other/?token=${token}`)).toBeNull();
    expect(resolveInviteToken(`https://moyeo-invite.pages.dev/trips/invite/${token}?next=/`)).toBeNull();
    expect(resolveInviteToken(`https://moyeo-invite.pages.dev/trips/invite/${token}#fragment`)).toBeNull();
  });

  test("builds native and canonical destinations without changing the token", () => {
    expect(buildNativeInviteUrl(token)).toBe(`com.beomseok.moyeo://trips/invite/${token}`);
    expect(canonicalInviteUrl(token)).toBe(`https://moyeo-invite.pages.dev/invite/?token=${token}`);
    expect(buildNativeInviteUrl("bad token")).toBeNull();
  });
});

describe("platform and store contract", () => {
  test("links the two published listings of the production deployment", () => {
    expect(getStoreDestination("ios", deploymentConfig)?.url).toBe("https://apps.apple.com/app/id6791827980");
    expect(getStoreDestination("android", deploymentConfig)?.url).toBe(
      "https://play.google.com/store/apps/details?id=com.beomseok.moyeo",
    );
  });

  test("offers one store to a phone and both to a computer", () => {
    const urls = (platform) => getStoreDestinations(platform, deploymentConfig).map((store) => new URL(store.url).host);
    expect(urls("ios")).toEqual(["apps.apple.com"]);
    expect(urls("android")).toEqual(["play.google.com"]);
    expect(urls("unknown")).toEqual(["apps.apple.com", "play.google.com"]);
    expect(getStoreDestinations("unknown", {})).toEqual([]);
  });

  test("detects Android, iOS, iPad desktop UA, and unknown clients", () => {
    expect(detectPlatform({ userAgent: "Mozilla/5.0 (Linux; Android 15)" })).toBe("android");
    expect(detectPlatform({ userAgent: "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0)" })).toBe("ios");
    expect(detectPlatform({ platform: "MacIntel", maxTouchPoints: 5 })).toBe("ios");
    expect(detectPlatform({ userAgent: "Mozilla/5.0 (X11; Linux x86_64)" })).toBe("unknown");
  });

  test("fails closed unless a store listing and identifier are both verified", () => {
    expect(getStoreDestination("ios", { appleAppStoreId: "1234567890", appleListingVerified: false })).toBeNull();
    expect(getStoreDestination("android", { googlePlayPackageName: "com.beomseok.moyeo", googlePlayListingVerified: false })).toBeNull();
    expect(getStoreDestination("ios", { appleAppStoreId: "not-an-id", appleListingVerified: true })).toBeNull();
    expect(getStoreDestination("unknown", { appleAppStoreId: "1234567890", appleListingVerified: true })).toBeNull();
  });

  test("builds only platform-correct verified store URLs", () => {
    expect(getStoreDestination("ios", { appleAppStoreId: "1234567890", appleListingVerified: true })).toEqual({
      label: "App Store에서 다운로드",
      url: "https://apps.apple.com/app/id1234567890",
    });
    expect(getStoreDestination("android", { googlePlayPackageName: "com.beomseok.moyeo", googlePlayListingVerified: true })).toEqual({
      label: "Google Play에서 다운로드",
      url: "https://play.google.com/store/apps/details?id=com.beomseok.moyeo",
    });
  });
});

describe("copy behavior", () => {
  test("copies the validated token exactly", async () => {
    const writes = [];
    expect(await copyInviteCode(token, { writeText: async (value) => writes.push(value) })).toBe(true);
    expect(writes).toEqual([token]);
  });

  test("reports unavailable clipboard and write failures", async () => {
    expect(await copyInviteCode(token, undefined)).toBe(false);
    expect(await copyInviteCode(token, { writeText: async () => { throw new Error("denied"); } })).toBe(false);
    expect(await copyInviteCode("invalid", { writeText: async () => {} })).toBe(false);
  });
});
