import { listTrips } from "@/data/tripRepository";
import { TripsClient } from "./TripsClient";

export default async function TripsPage() {
  const trips = await listTrips();

  return (
    <TripsClient trips={trips} />
  );
}
