import { listTrips, getTripWorkspace } from "@/data/tripRepository";
import { TripsClient } from "./TripsClient";

export const dynamic = "force-dynamic";

export default async function TripsPage() {
  const trips = await listTrips();

  const tripsWithMembers = await Promise.all(
    trips.map(async (trip) => {
      const workspace = await getTripWorkspace(trip.id);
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
