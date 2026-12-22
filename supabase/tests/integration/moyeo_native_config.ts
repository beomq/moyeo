import { z } from "zod";

export const nativeActor = z.enum(["owner", "editor", "viewer"]);
const origin = "http://127.0.0.1:56321";
const fixtureUser = z.strictObject({
	id: z.uuid(),
	credentials: z.strictObject({
		email: z.string(),
		password: z.string().refine((value) => value.endsWith("Aa1!") && z.uuid().safeParse(value.slice(0, -4)).success),
	}),
});
const fixture = z.object({
	version: z.literal(1),
	users: z.object({ owner: fixtureUser, editor: fixtureUser, viewer: fixtureUser }),
});

// Key provenance comes from verified stack status. As in ClientConfig, also
// reject server-only key types even if they were mislabeled as ANON_KEY.
function publicKey(key: string) {
	if (/service[_-]role|private[_ ]key|password|secret|-----begin/i.test(key)) return false;
	if (/^sb_publishable_[a-zA-Z0-9_-]+$/.test(key)) return true;
	if (!/^[\w-]{1,8192}\.[\w-]{1,5462}\.[\w-]{1,8192}$/.test(key)) return false;
	const [header, payload, signature] = key.split(".");
	if (!header || !payload || !signature || signature.length % 4 === 1) return false;
	const decode = (segment: string) => Buffer.from(segment, "base64url").toString("utf8");
	const claims = decode(payload);
	const parsed: unknown = JSON.parse(claims);
	return z.object({}).safeParse(JSON.parse(decode(header))).success &&
		z.object({ role: z.literal("anon") }).safeParse(parsed).success && JSON.stringify(parsed) === claims;
}

type NativeSource = {
	readonly run: string;
	readonly apiUrl: URL;
	readonly dbPort: number;
	readonly anonKey: string;
};

export function nativeDefines(stack: NativeSource, text: string, actor: z.infer<typeof nativeActor>) {
	if (stack.apiUrl.href !== `${origin}/` || stack.dbPort !== 56322 || !publicKey(stack.anonKey)) {
		return undefined;
	}
	const { users } = fixture.parse(JSON.parse(text));
	const { email, password } = users[actor].credentials;
	const prefix = `qa-${actor}-${stack.run.slice(0, 6)}-`;
	const suffix = "@example.invalid";
	if (!email.startsWith(prefix) || !email.endsWith(suffix) ||
		!z.uuid().safeParse(email.slice(prefix.length, -suffix.length)).success) return undefined;
	return {
		NEXT_PUBLIC_SUPABASE_URL: origin,
		NEXT_PUBLIC_SUPABASE_ANON_KEY: stack.anonKey,
		MOYEO_NATIVE_SCHEME: "com.beomseok.moyeo",
		MOYEO_LOCAL_TEST_EMAIL: email,
		MOYEO_LOCAL_TEST_PASSWORD: password,
	};
}
