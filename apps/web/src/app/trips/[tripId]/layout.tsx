import { QueryClient, HydrationBoundary, dehydrate } from "@tanstack/react-query";
import { notFound } from "next/navigation";
import {
  getAuthenticatedViewerId,
  getTripWorkspace,
} from "@/data/tripRepository";
import { ViewerIdentityBoundary } from "@/providers/QueryProvider";
import { parseTripId, workspaceQueryKey } from "@/lib/workspaceIdentity";

export const dynamic = "force-dynamic";
export const revalidate = 0;
export const fetchCache = "force-no-store";

export default async function TripLayout({
  children,
  params,
}: {
  children: React.ReactNode;
  params: Promise<{ tripId: string }>;
}) {
  const { tripId } = await params;
  const viewerId = await getAuthenticatedViewerId();
  const typedTripId = parseTripId(tripId);
  if (viewerId === null || typedTripId === null) {
    notFound();
  }
  const queryClient = new QueryClient();

  await queryClient.prefetchQuery({
    queryKey: workspaceQueryKey(viewerId, typedTripId),
    queryFn: () => getTripWorkspace(viewerId, typedTripId, false),
  });

  return (
    <ViewerIdentityBoundary viewerId={viewerId}>
      <HydrationBoundary state={dehydrate(queryClient)}>
        {children}
      </HydrationBoundary>
    </ViewerIdentityBoundary>
  );
}
