import { QueryClient, HydrationBoundary, dehydrate } from "@tanstack/react-query";
import { getTripWorkspace } from "@/data/tripRepository";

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
    queryKey: ["tripWorkspace", tripId],
    queryFn: () => getTripWorkspace(tripId, { includePhotos: false }),
  });

  return (
    <HydrationBoundary state={dehydrate(queryClient)}>
      {children}
    </HydrationBoundary>
  );
}
