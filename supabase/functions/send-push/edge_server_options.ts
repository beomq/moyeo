export function resolvePushEdgePort(
	environment: ReadonlyMap<string, string>,
): number {
	const rawPort = environment.get("PORT");
	if (rawPort === undefined) return 8000;
	const port = Number(rawPort);
	return Number.isInteger(port) && port >= 1 && port <= 65_535 ? port : 8000;
}
