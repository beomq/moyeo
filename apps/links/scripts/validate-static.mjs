import { access, readFile } from "node:fs/promises";
import { resolve } from "node:path";

const root = resolve(import.meta.dir, "..");
const required = [
  ".nojekyll",
  "_headers",
  "404.html",
  "DESIGN.md",
  "config.js",
  "invite/index.html",
  "assets/app.js",
  "assets/styles.css",
  "assets/moyeo-wordmark.png",
  "showcase.html",
  ".well-known/apple-app-site-association",
  ".well-known/assetlinks.json",
];

await Promise.all(required.map((path) => access(resolve(root, path))));

const [html, app, config, fallback, appleAssociationSource, androidAssociationSource, headers] = await Promise.all([
  readFile(resolve(root, "invite/index.html"), "utf8"),
  readFile(resolve(root, "assets/app.js"), "utf8"),
  readFile(resolve(root, "config.js"), "utf8"),
  readFile(resolve(root, "404.html"), "utf8"),
  readFile(resolve(root, ".well-known/apple-app-site-association"), "utf8"),
  readFile(resolve(root, ".well-known/assetlinks.json"), "utf8"),
  readFile(resolve(root, "_headers"), "utf8"),
]);

const appleAssociation = JSON.parse(appleAssociationSource);
const androidAssociation = JSON.parse(androidAssociationSource);
const failures = [];
if (!html.includes('lang="ko"') || !html.includes('aria-live="polite"')) failures.push("semantic Korean document/live feedback missing");
if (!html.includes('data-open-app') || !html.includes('data-store-action')) failures.push("required actions missing");
if (!html.includes('<link rel="canonical" href="https://moyeo-invite.pages.dev/invite/">')) failures.push("production canonical invite URL missing");
if (/https:\/\/beomq\.github\.io\/(?:invite|trips\/invite)/.test(html + app)) failures.push("provisional invite origin remains");
if (/apps\.apple\.com|play\.google\.com/.test(html + config)) failures.push("active store URL present in unverified deployment config");
if (!config.includes('appleAppStoreId: "6791827980"') || !config.includes('googlePlayPackageName: "com.beomseok.moyeo"')) failures.push("production store identifiers missing");
if (!config.includes("appleListingVerified: false") || !config.includes("googlePlayListingVerified: false")) failures.push("unreleased store listings do not fail closed");
if (/innerHTML|document\.write|eval\s*\(/.test(app)) failures.push("unsafe dynamic rendering API present");
if (!app.includes("textContent = token")) failures.push("invite token is not rendered through textContent");
if (!fallback.includes('/assets/legacy-redirect.js')) failures.push("legacy path compatibility bridge missing");
if (html.includes("googletag") || html.includes("gtag(") || html.includes("analytics")) failures.push("tracker marker present");
if (/supabase|anon[_-]?key|service[_-]?role/i.test(html + app + config)) failures.push("backend credential/config marker present");
if (appleAssociation?.applinks?.details?.[0]?.appID !== "Q4E6NKD9VN.com.beomseok.moyeo") failures.push("Apple association identity mismatch");
if (!appleAssociation?.applinks?.details?.[0]?.paths?.includes("/invite/*")) failures.push("Apple invite association path missing");
if (androidAssociation?.[0]?.target?.package_name !== "com.beomseok.moyeo") failures.push("Android association package mismatch");
if (androidAssociation?.[0]?.target?.sha256_cert_fingerprints?.[0] !== "42:EE:47:D0:41:54:A8:40:C9:6D:3A:06:10:47:40:0E:F8:EE:03:F4:C8:A7:83:66:36:BD:64:FB:92:EF:33:63") failures.push("Android association signing fingerprint mismatch");
for (const associationPath of ["/.well-known/apple-app-site-association", "/.well-known/assetlinks.json"]) {
  const rule = headers.split("\n\n").find((block) => block.startsWith(associationPath));
  if (!rule?.includes("Content-Type: application/json")) failures.push(`${associationPath} JSON content-type header missing`);
}
for (const invitePath of ["/invite", "/invite/*", "/trips/invite/*"]) {
  const rule = headers.split("\n\n").find((block) => block.startsWith(`${invitePath}\n`));
  if (!rule?.includes("Cache-Control: private, no-store")) failures.push(`${invitePath} private no-store header missing`);
  if (!rule?.includes("Referrer-Policy: no-referrer")) failures.push(`${invitePath} referrer policy missing`);
}

if (failures.length) {
  for (const failure of failures) console.error(`FAIL: ${failure}`);
  process.exit(1);
}

console.log(`Validated ${required.length} static artifacts; store links remain fail-closed.`);
