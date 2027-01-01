import { createSupabasePushAuthorizer } from "../../functions/send-push/push_authorizer.ts";
import { parsePushRequest } from "../../functions/send-push/push_contract.ts";

const tripId = "48000000-0000-4000-8000-000000000101";

function row(number: number, change: object = {}) {
	return {
		notification_id: `48000000-0000-4000-8000-00000000030${number}`,
		recipient_id: "48000000-0000-4000-8000-000000000001",
		title: "새 멤버",
		body: "지수님이 여행에 참여했어요.",
		url: `/trips/${tripId}`,
		...change,
	};
}

Deno.test("one notice that cannot be sent does not take the others along", async () => {
	const request = parsePushRequest({ tripId });
	if (request === null) throw new TypeError("invalid_fixture");
	const realFetch = globalThis.fetch;
	globalThis.fetch = () =>
		Promise.resolve(
			Response.json([
				row(1),
				row(2, { body: "가".repeat(501) }),
				row(3, { url: "https://attacker.example" }),
				row(4),
			]),
		);
	try {
		const outcome = await createSupabasePushAuthorizer({
			url: "http://supabase.invalid",
			serviceRoleKey: "synthetic",
		}).claim("48000000-0000-4000-8000-000000000002", request.tripId);

		const sent = outcome.kind === "claimed"
			? outcome.messages.map((message) => message.notification_id)
			: [];
		if (sent.join() !== [row(1), row(4)].map((kept) => kept.notification_id).join()) {
			throw new TypeError(`unexpected claim ${sent.join()}`);
		}
	} finally {
		globalThis.fetch = realFetch;
	}
});
