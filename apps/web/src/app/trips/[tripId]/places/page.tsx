import { notFound } from "next/navigation";
import { getAuthenticatedViewerId, getTripWorkspace } from "@/data/tripRepository";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { parseTripId } from "@/lib/workspaceIdentity";
import type { ShoppingItem } from "@/lib/types";
import { WishlistClient } from "./WishlistClient";

type PlacesPageProps = {
  readonly params: Promise<{ readonly tripId: string }>;
};

export const dynamic = "force-dynamic";

export default async function PlacesPage({ params }: PlacesPageProps) {
  const { tripId } = await params;
  const viewerId = await getAuthenticatedViewerId();
  const typedTripId = parseTripId(tripId);
  if (viewerId === null || typedTripId === null) {
    notFound();
  }
  const workspace = await getTripWorkspace(viewerId, typedTripId, false);
  if (workspace === null) notFound();

  const { trip, schedules, places, members, scheduleVotes } = workspace;
  const wishlistSchedules = schedules
    .filter((schedule) => schedule.status === "wishlist")
    .sort((left, right) => left.sortOrder - right.sortOrder);

  // 사고싶은 물건 (본인 것만 — RLS가 보장)
  let shoppingItems: ShoppingItem[] = [];
  const supabase = await createSupabaseServerClient();
  if (supabase) {
    const { data } = await supabase
      .from("shopping_items")
      .select("*")
      .eq("trip_id", tripId)
      .order("created_at", { ascending: false });
    if (data) {
      shoppingItems = data.map((row) => ({
        id: row.id,
        tripId: row.trip_id,
        name: row.name,
        category: row.category,
        targetPrice: row.target_price,
        actualPrice: row.actual_price,
        currency: row.currency,
        memo: row.memo ?? "",
        isPurchased: row.is_purchased,
        createdBy: row.created_by,
        createdAt: row.created_at
      }));
    }
  }

  return (
    <WishlistClient
      trip={trip}
      wishlistSchedules={wishlistSchedules}
      places={places}
      members={members}
      scheduleVotes={scheduleVotes}
      shoppingItems={shoppingItems}
    />
  );
}
