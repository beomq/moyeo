import { canonicalInviteUrl, resolveInviteToken } from "./app.js";

const token = resolveInviteToken(globalThis.location.href);
const destination = token ? canonicalInviteUrl(token, globalThis.location.origin) : new URL("/invite/", globalThis.location.origin).href;
globalThis.location.replace(destination);
