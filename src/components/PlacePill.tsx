import { placeCategoryLabels } from "@/lib/constants";
import type { Place } from "@/lib/types";

type PlacePillProps = {
  readonly place: Place;
};

export function PlacePill({ place }: PlacePillProps) {
  return (
    <span className={`place-pill place-pill--${place.category}`}>
      {placeCategoryLabels[place.category]} · {place.name}
    </span>
  );
}
