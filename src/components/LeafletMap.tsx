"use client";

import { useEffect, useRef, useState } from "react";
import { placeCategoryLabels } from "@/lib/constants";
import type { Place } from "@/lib/types";
import type { Map as LeafletMapInstance } from "leaflet";

type LeafletMapProps = {
  readonly places: readonly Place[];
};

const popupEscapes: Record<string, string> = {
  "&": "&amp;",
  "<": "&lt;",
  ">": "&gt;",
  "\"": "&quot;",
  "'": "&#39;"
};

export function escapePopupText(text: string): string {
  return text.replace(/[&<>"']/gu, (character) => popupEscapes[character] ?? character);
}

function placePopup(place: Place): string {
  return `<strong>${escapePopupText(place.name)}</strong><br />${escapePopupText(placeCategoryLabels[place.category])}<br />${place.lat.toFixed(5)}, ${place.lng.toFixed(5)}`;
}

export function LeafletMap({ places }: LeafletMapProps) {
  const containerRef = useRef<HTMLDivElement>(null);
  const mapRef = useRef<LeafletMapInstance | null>(null);
  const [errorMessage, setErrorMessage] = useState<string | null>(null);

  useEffect(() => {
    let isActive = true;

    async function mountMap(): Promise<void> {
      const container = containerRef.current;
      if (container === null || mapRef.current !== null || places.length === 0) {
        return;
      }
      const leaflet = await import("leaflet");
      if (!isActive) {
        return;
      }
      const firstPlace = places[0];
      if (firstPlace === undefined) {
        return;
      }
      const map = leaflet.map(container).setView([firstPlace.lat, firstPlace.lng], 12);
      mapRef.current = map;
      leaflet
        .tileLayer("https://{s}.tile.openstreetmap.org/{z}/{x}/{y}.png", {
          attribution: "© OpenStreetMap contributors",
          maxZoom: 19
        })
        .addTo(map);
      const bounds = leaflet.latLngBounds([]);
      for (const place of places) {
        const position = leaflet.latLng(place.lat, place.lng);
        bounds.extend(position);
        leaflet.marker(position).bindPopup(placePopup(place)).addTo(map);
      }
      if (bounds.isValid()) {
        map.fitBounds(bounds.pad(0.18));
      }
    }

    mountMap().catch((error: unknown) => {
      if (error instanceof Error) {
        setErrorMessage(error.message);
        return;
      }
      setErrorMessage("Leaflet 지도를 불러오지 못했습니다.");
    });

    return () => {
      isActive = false;
      const map = mapRef.current;
      if (map !== null) {
        map.remove();
        mapRef.current = null;
      }
    };
  }, [places]);

  if (places.length === 0) {
    return <div className="map-canvas">좌표가 있는 장소를 추가하면 Leaflet 지도가 표시됩니다.</div>;
  }

  return (
    <div className="map-frame">
      <div ref={containerRef} className="leaflet-map" aria-label="Leaflet 장소 지도" />
      {errorMessage === null ? null : <p className="map-error">{errorMessage}</p>}
    </div>
  );
}
