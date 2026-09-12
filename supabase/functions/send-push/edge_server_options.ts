export function resolvePushEdgePort(
	environment: ReadonlyMap<string, string | undefined>,
): number {
	const rawPort = environment.get("PORT");
	if (rawPort === undefined) return 8000;
	const port = Number(rawPort);
	if (
		!/^\d+$/.test(rawPort) ||
		!Number.isSafeInteger(port) ||
		port < 0 ||
		port > 65_535
	) {
		throw new TypeError("invalid_send_push_edge_port");
	}
	return port;
}
