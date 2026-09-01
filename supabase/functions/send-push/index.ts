import { resolvePushEdgePort } from "./edge_server_options.ts";
import { createSupabasePushAuthorizer } from "./push_authorizer.ts";
import { createPushDispatcher } from "./push_delivery.ts";
import { createPushHandler } from "./push_handler.ts";

function requiredEnvironment(name: string): string {
	const value = Deno.env.get(name);
	if (value === undefined || value.length === 0) {
		throw new TypeError(`missing_environment:${name}`);
	}
	return value;
}

const environment = new Map(Object.entries(Deno.env.toObject()));
const supabaseUrl = requiredEnvironment("SUPABASE_URL");
const authorizer = createSupabasePushAuthorizer({
	url: supabaseUrl,
	anonKey: requiredEnvironment("SUPABASE_ANON_KEY"),
});

Deno.serve(
	{ port: resolvePushEdgePort(environment) },
	createPushHandler({
		authorizer,
		createDispatcher: () =>
			createPushDispatcher({
				supabaseUrl,
				serviceRoleKey: requiredEnvironment("SUPABASE_SERVICE_ROLE_KEY"),
				serviceAccountJson: Deno.env.get("FIREBASE_SERVICE_ACCOUNT_KEY"),
				vapidPublicKey: Deno.env.get("VAPID_PUBLIC_KEY"),
				vapidPrivateKey: Deno.env.get("VAPID_PRIVATE_KEY"),
				vapidSubject:
					Deno.env.get("VAPID_SUBJECT") ?? "mailto:contact@moyeo.io",
			}),
	}),
);
