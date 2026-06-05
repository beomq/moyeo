"use client";

import { useState } from "react";
import { createPlaceAction } from "@/app/actions";
import { CustomSelect } from "@/components/CustomSelect";
import { placeCategories, placeCategoryLabels, type PlaceCategory } from "@/lib/constants";
import { placePhotoProxyUrl, type PlaceSearchResult } from "@/lib/placeSearch";
import type { Trip } from "@/lib/types";
import { usePlaceSearch } from "@/lib/usePlaceSearch";

type AddPlaceModalProps = {
  readonly trip: Trip;
  readonly onClose: () => void;
  readonly redirectTo?: string;
  readonly isWishlist?: boolean;
};

function coercePlaceCategory(value: string): PlaceCategory {
  return placeCategories.find((category) => category === value) ?? "etc";
}

export function AddPlaceModal({ trip, onClose, redirectTo, isWishlist }: AddPlaceModalProps) {
  const prefix = trip.title.replace(/\s*여행\s*$/, "").trim();
  const placeSearch = usePlaceSearch();
  const [selectedPlace, setSelectedPlace] = useState<PlaceSearchResult | null>(null);
  const [customMemo, setCustomMemo] = useState("");
  const [category, setCategory] = useState<PlaceCategory>("etc");

  async function handleSearch(event: React.FormEvent<HTMLFormElement>): Promise<void> {
    event.preventDefault();
    setSelectedPlace(null);
    await placeSearch.search(prefix);
  }

  function handleSelectPlace(place: PlaceSearchResult): void {
    setSelectedPlace(place);
    setCategory(place.category);
  }

  function handleCategoryChange(value: string): void {
    setCategory(coercePlaceCategory(value));
  }

  // 구글 사진이 있으면 서버 프록시 URL, 없으면 카테고리 기본 이미지를 커버로 사용한다.
  function coverImageFor(place: PlaceSearchResult): string {
    return place.photoName === null ? place.coverImage : placePhotoProxyUrl(place.photoName);
  }

  const serializedMemo = selectedPlace === null ? customMemo : `[coverImage: ${coverImageFor(selectedPlace)}]\n${customMemo}`;

  return (
    <div
      style={{
        position: "fixed",
        inset: 0,
        backgroundColor: "rgba(0, 0, 0, 0.4)",
        backdropFilter: "blur(6px)",
        zIndex: 2000,
        display: "flex",
        alignItems: "flex-end",
        justifyContent: "center"
      }}
      onClick={onClose}
    >
      <div
        className="mobile-frame"
        style={{
          background: "var(--bg)",
          width: "100%",
          borderTopLeftRadius: "28px",
          borderTopRightRadius: "28px",
          padding: "24px",
          boxShadow: "0 -10px 40px rgba(0,0,0,0.15)",
          maxHeight: "85vh",
          overflowY: "auto",
          paddingBottom: "40px"
        }}
        onClick={(event) => event.stopPropagation()}
      >
        <div className="flex justify-between items-center mb-6" style={{ borderBottom: "1px solid var(--border)", paddingBottom: "12px" }}>
          <div style={{ display: "flex", alignItems: "center", gap: "8px" }}>
            <i className="fa-solid fa-map-location-dot" style={{ color: "var(--accent)", fontSize: "20px" }}></i>
            <h2 style={{ fontSize: "18px", fontWeight: 900 }}>새 장소 등록 (구글맵 검색)</h2>
          </div>
          <button onClick={onClose} style={{ fontSize: "20px", color: "var(--muted)" }}>
            <i className="fa-solid fa-xmark"></i>
          </button>
        </div>

        <form onSubmit={handleSearch} style={{ display: "flex", gap: "8px", marginBottom: "20px", alignItems: "stretch" }}>
          <input
            type="text"
            placeholder="구글 지도 장소명 또는 주소 검색..."
            value={placeSearch.query}
            onChange={(event) => placeSearch.setQuery(event.target.value)}
            style={{ flex: 1, padding: "12px", height: "46px", borderRadius: "12px", border: "1px solid var(--border)", backgroundColor: "var(--surface)", color: "var(--fg)", boxSizing: "border-box", margin: 0 }}
          />
          <button type="submit" className="btn-primary" style={{ height: "46px", padding: "0 20px", borderRadius: "12px", boxSizing: "border-box", border: "1px solid transparent", margin: 0, display: "inline-flex", alignItems: "center", justifyContent: "center" }} disabled={placeSearch.isSearching}>
            {placeSearch.isSearching ? <i className="fa-solid fa-spinner fa-spin"></i> : <i className="fa-solid fa-magnifying-glass"></i>}
          </button>
        </form>

        {placeSearch.errorMessage === null ? null : (
          <p style={{ fontSize: "12px", color: "var(--danger)", marginBottom: "12px" }}>{placeSearch.errorMessage}</p>
        )}

        {!selectedPlace && placeSearch.hasSearched && (
          <div style={{ marginBottom: "20px" }}>
            <div style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", marginBottom: "8px" }}>구글맵 검색 결과 후보 ({placeSearch.results.length})</div>
            <div style={{ display: "grid", gap: "10px", maxHeight: "220px", overflowY: "auto", paddingRight: "4px" }}>
              {placeSearch.results.map((result) => (
                <div
                  key={`${result.name}-${result.lat}-${result.lng}`}
                  onClick={() => handleSelectPlace(result)}
                  className="card"
                  style={{
                    padding: "12px",
                    marginBottom: 0,
                    cursor: "pointer",
                    display: "flex",
                    gap: "12px",
                    alignItems: "center",
                    border: "1px solid var(--border)",
                    backgroundColor: "var(--surface)",
                    borderRadius: "16px",
                    transition: "transform 0.2s ease"
                  }}
                >
                  <img src={coverImageFor(result)} alt={result.name} style={{ width: "48px", height: "48px", objectFit: "cover", borderRadius: "10px", flexShrink: 0 }} />
                  <div style={{ overflow: "hidden" }}>
                    <h4 style={{ fontSize: "13px", fontWeight: 700, color: "var(--fg)", whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{result.name}</h4>
                    <p style={{ fontSize: "11px", color: "var(--muted)", marginTop: "2px", whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{result.address}</p>
                  </div>
                </div>
              ))}
            </div>
          </div>
        )}

        {selectedPlace && (
          <div>
            <div className="card" style={{ padding: "16px", backgroundColor: "var(--surface)", border: "2px solid var(--accent)", borderRadius: "20px", position: "relative", marginBottom: "20px" }}>
              <button
                onClick={() => setSelectedPlace(null)}
                style={{
                  position: "absolute",
                  top: "12px",
                  right: "12px",
                  fontSize: "11px",
                  color: "var(--accent)",
                  fontWeight: 700,
                  backgroundColor: "var(--accent-subtle)",
                  padding: "4px 8px",
                  borderRadius: "8px"
                }}
              >
                재검색 <i className="fa-solid fa-rotate-left" style={{ fontSize: "9px" }}></i>
              </button>
              <div style={{ display: "flex", gap: "14px", alignItems: "center" }}>
                <img src={coverImageFor(selectedPlace)} alt={selectedPlace.name} style={{ width: "70px", height: "70px", objectFit: "cover", borderRadius: "12px", flexShrink: 0 }} />
                <div style={{ overflow: "hidden" }}>
                  <span className="badge" style={{ marginBottom: "6px", fontSize: "10px" }}>{placeCategoryLabels[category]}</span>
                  <h3 style={{ fontSize: "15px", fontWeight: 800, color: "var(--fg)", whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{selectedPlace.name}</h3>
                  <p style={{ fontSize: "11px", color: "var(--muted)", marginTop: "2px", whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{selectedPlace.address}</p>
                </div>
              </div>
            </div>

            <form className="stacked-form" action={createPlaceAction} onSubmit={onClose}>
              <input name="tripId" type="hidden" value={trip.id} />
              {redirectTo === undefined ? null : <input name="redirectTo" type="hidden" value={redirectTo} />}
              {isWishlist && <input name="isWishlist" type="hidden" value="true" />}
              <input name="name" type="hidden" value={selectedPlace.name} />
              <input name="address" type="hidden" value={selectedPlace.address} />
              <input name="lat" type="hidden" value={selectedPlace.lat} />
              <input name="lng" type="hidden" value={selectedPlace.lng} />
              <input name="memo" type="hidden" value={serializedMemo} />

              <div className="input-group">
                <label>카테고리 분류</label>
                <CustomSelect
                  name="category"
                  value={category}
                  onChange={handleCategoryChange}
                  options={placeCategories.map((placeCategory) => ({
                    value: placeCategory,
                    label: placeCategoryLabels[placeCategory]
                  }))}
                />
              </div>

              <div className="input-group">
                <label>장소 상세 메모</label>
                <textarea
                  placeholder="예: 맛있는 와규 전문 야끼니꾸 식당. 예약 필수!"
                  value={customMemo}
                  onChange={(event) => setCustomMemo(event.target.value)}
                  style={{ minHeight: "80px", padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%" }}
                />
              </div>

              <button className="btn-primary" type="submit" style={{ width: "100%", height: "50px", borderRadius: "12px", fontSize: "15px", fontWeight: 800 }}>
                <i className="fa-solid fa-location-arrow"></i> 장소 등록 완료
              </button>
            </form>
          </div>
        )}
      </div>
    </div>
  );
}
