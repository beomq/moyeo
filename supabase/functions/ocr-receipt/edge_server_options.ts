const defaultOcrEdgePort = 8000;

export function resolveOcrEdgePort(
	environment: ReadonlyMap<string, string | undefined>,
): number {
	const configured = environment.get("PORT");
	if (configured === undefined) return defaultOcrEdgePort;
	const port = Number(configured);
	if (!Number.isSafeInteger(port) || port < 1024 || port > 65535) {
		throw new TypeError("invalid_ocr_edge_port");
	}
	return port;
}
