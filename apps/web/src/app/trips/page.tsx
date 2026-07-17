import { getAuthenticatedViewerId, getTripWorkspace } from "@/data/tripRepository";
import { listTrips } from "@/data/tripListRepository";
import { parseTripId } from "@/lib/workspaceIdentity";
import { TripsClient } from "./TripsClient";

export const dynamic = "force-dynamic";

export default async function TripsPage() {
  const viewerId = await getAuthenticatedViewerId();
  const trips = viewerId === null ? [] : await listTrips(viewerId);

  const tripsWithMembers = await Promise.all(
    trips.map(async (trip) => {
      const tripId = parseTripId(trip.id);
      const workspace =
        viewerId === null || tripId === null
          ? null
          : await getTripWorkspace(viewerId, tripId);
      return {
        ...trip,
        members: workspace?.members ?? []
      };
    })
  );

  return (
    <TripsClient trips={tripsWithMembers} />
  );
}
