import { notFound } from "next/navigation";
import { getTripWorkspace } from "@/data/tripRepository";
import { WishlistClient } from "./WishlistClient";

type PlacesPageProps = {
  readonly params: Promise<{ readonly tripId: string }>;
};

export const dynamic = "force-dynamic";

export default async function PlacesPage({ params }: PlacesPageProps) {
  const { tripId } = await params;
  const workspace = await getTripWorkspace(tripId, { includePhotos: false });
  if (workspace === null) notFound();

  const { trip, schedules, places, members, scheduleVotes } = workspace;
  const wishlistSchedules = schedules
    .filter((schedule) => schedule.status === "wishlist")
    .sort((left, right) => left.sortOrder - right.sortOrder);

  return (
    <WishlistClient
      trip={trip}
      wishlistSchedules={wishlistSchedules}
      places={places}
      members={members}
      scheduleVotes={scheduleVotes}
    />
  );
}
