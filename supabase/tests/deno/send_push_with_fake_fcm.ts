// Runs the real send-push with Google's two addresses led to FAKE_GOOGLE_URL.
const google = new Set(["oauth2.googleapis.com", "fcm.googleapis.com"]);
const fake = Deno.env.get("FAKE_GOOGLE_URL");
if (fake === undefined) throw new TypeError("missing_environment:FAKE_GOOGLE_URL");

const realFetch = globalThis.fetch;
globalThis.fetch = (input, init) => {
	const request = new Request(input, init);
	const url = new URL(request.url);
	return google.has(url.hostname)
		? realFetch(new Request(new URL(url.pathname, fake), request))
		: realFetch(request);
};

await import("../../functions/send-push/index.ts");
