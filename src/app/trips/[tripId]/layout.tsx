import { QueryClient, HydrationBoundary, dehydrate } from "@tanstack/react-query";
import { getTripWorkspace } from "@/data/tripRepository";
import { WORKSPACE_QUERY_KEY } from "@/lib/useTripWorkspace";

export default async function TripLayout({
  children,
  params,
}: {
  children: React.ReactNode;
  params: Promise<{ tripId: string }>;
}) {
  const { tripId } = await params;
  const queryClient = new QueryClient();

  await queryClient.prefetchQuery({
    queryKey: WORKSPACE_QUERY_KEY(tripId),
    queryFn: () => getTripWorkspace(tripId),
  });

  return (
    <HydrationBoundary state={dehydrate(queryClient)}>
      {children}
    </HydrationBoundary>
  );
}
