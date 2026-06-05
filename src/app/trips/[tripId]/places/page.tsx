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

  const { trip, places, members, wishlistVotes } = workspace;
  const wishlistPlaces = places.filter(p => p.isWishlist);

  return (
    <WishlistClient
      trip={trip}
      places={wishlistPlaces}
      allPlaces={places}
      members={members}
      initialVotes={wishlistVotes}
    />
  );
}
