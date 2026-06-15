import Link from "next/link";
import { TripNav } from "./TripNav";
import type { Trip } from "@/lib/types";

type TripHeaderProps = {
  readonly trip: Trip;
};

export function TripHeader({ trip }: TripHeaderProps) {
  return (
    <header className="trip-header">
      <div>
        <Link className="eyebrow-link" href="/trips">
          모든 여행
        </Link>
        <h1>{trip.title}</h1>
        <p>{trip.description}</p>
      </div>
      <div className="trip-header__meta">
        <span>{trip.startDate}</span>
        <span>{trip.endDate}</span>
        <strong>{trip.baseCurrency}</strong>
      </div>
      <TripNav tripId={trip.id} />
    </header>
  );
}
