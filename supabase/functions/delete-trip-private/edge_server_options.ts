const defaultDeleteTripEdgePort = 18082;

export function resolveDeleteTripEdgePort(
  environment: ReadonlyMap<string, string | undefined>,
): number {
  const configured = environment.get("PORT");
  if (configured === undefined) return defaultDeleteTripEdgePort;
  const port = Number(configured);
  if (!Number.isSafeInteger(port) || port < 1024 || port > 65535) {
    throw new TypeError("invalid_delete_trip_edge_port");
  }
  return port;
}
