import { redirect } from "next/navigation";

type PlacesPageProps = {
  readonly params: Promise<{ readonly tripId: string }>;
};

export default async function PlacesPage({ params }: PlacesPageProps) {
  const { tripId } = await params;
  redirect(`/trips/${tripId}/schedule`);
}
