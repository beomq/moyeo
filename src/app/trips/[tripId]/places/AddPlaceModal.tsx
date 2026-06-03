"use client";

import { useState } from "react";
import { createPlaceAction } from "@/app/actions";
import { CustomSelect } from "@/components/CustomSelect";
import { placeCategories, placeCategoryLabels } from "@/lib/constants";
import type { Trip } from "@/lib/types";

type AddPlaceModalProps = {
  readonly trip: Trip;
  readonly onClose: () => void;
  readonly redirectTo?: string;
};

type SearchResult = {
  name: string;
  address: string;
  lat: number;
  lng: number;
  coverImage: string;
  category: string;
};

const MOCK_SEARCH_RESULTS: SearchResult[] = [
  {
    name: "기리시마 치쿠산 야끼니꾸 🥩",
    address: "Kagoshima, Kirishima-si, 123-45",
    lat: 31.8012,
    lng: 130.7231,
    coverImage: "https://images.unsplash.com/photo-1598515214211-89d3c73ae83b?q=80&w=800",
    category: "restaurant"
  },
  {
    name: "시로야마 공원 전망대 ⛰️",
    address: "Kagoshima-si, Shiroyama-cho 22-1",
    lat: 31.5965,
    lng: 130.5518,
    coverImage: "https://images.unsplash.com/photo-1493976040374-85c8e12f0c0e?q=80&w=800",
    category: "landmark"
  },
  {
    name: "패밀리마트 가고시마 츄오역점 🏪",
    address: "Kagoshima-si, Chuo-cho 1-1",
    lat: 31.5838,
    lng: 130.5414,
    coverImage: "https://images.unsplash.com/photo-1578916171728-46686eac8d58?q=80&w=800",
    category: "shopping"
  },
  {
    name: "이부스키 헬시랜드 온천 ♨️",
    address: "Kagoshima, Ibusuki-si, Gyokuta 45-6",
    lat: 31.2214,
    lng: 130.6312,
    coverImage: "https://images.unsplash.com/photo-1540555700478-4be289fbecef?q=80&w=800",
    category: "landmark"
  },
  {
    name: "도쿄 아사쿠사 센소지 신사 ⛩️",
    address: "Tokyo, Taito-ku, Asakusa 2-3-1",
    lat: 35.7148,
    lng: 139.7967,
    coverImage: "https://images.unsplash.com/photo-1503899036084-c55cdd92da26?q=80&w=800",
    category: "landmark"
  }
];

export function AddPlaceModal({ trip, onClose, redirectTo }: AddPlaceModalProps) {
  const [searchQuery, setSearchQuery] = useState("");
  const [searchResults, setSearchResults] = useState<SearchResult[]>([]);
  const [hasSearched, setHasSearched] = useState(false);
  const [searching, setSearching] = useState(false);

  // Selected Place State
  const [selectedPlace, setSelectedPlace] = useState<SearchResult | null>(null);
  const [customMemo, setCustomMemo] = useState("");
  const [category, setCategory] = useState("etc");

  async function handleSearch(e: React.FormEvent) {
    e.preventDefault();
    if (!searchQuery.trim()) return;

    setSearching(true);
    try {
      const res = await fetch(
        `https://nominatim.openstreetmap.org/search?format=json&q=${encodeURIComponent(
          searchQuery
        )}&limit=5&addressdetails=1`
      );
      if (!res.ok) throw new Error("Search request failed");
      const data = await res.json();

      if (data && Array.isArray(data) && data.length > 0) {
        const mappedResults: SearchResult[] = data.map((item: any) => {
          let category = "etc";
          if (item.class === "amenity" && (item.type === "restaurant" || item.type === "cafe" || item.type === "fast_food")) {
            category = item.type === "cafe" ? "cafe" : "restaurant";
          } else if (item.class === "tourism" && (item.type === "hotel" || item.type === "motel" || item.type === "hostel" || item.type === "guest_house")) {
            category = "accommodation";
          } else if (item.class === "tourism" || item.class === "historic") {
            category = "landmark";
          } else if (item.class === "shop") {
            category = "shopping";
          } else if (item.class === "highway" || item.class === "railway" || item.type === "aeroway" || item.type === "airport") {
            category = item.type === "airport" ? "airport" : "transport";
          }

          const fallbackCoverImages: Record<string, string> = {
            airport: "https://images.unsplash.com/photo-1542438408-abb260104ef3?q=80&w=400",
            accommodation: "https://images.unsplash.com/photo-1566073771259-6a8506099945?q=80&w=400",
            restaurant: "https://images.unsplash.com/photo-1517248135467-4c7edcad34c4?q=80&w=400",
            cafe: "https://images.unsplash.com/photo-1501339847302-ac426a4a7cbb?q=80&w=400",
            landmark: "https://images.unsplash.com/photo-1493976040374-85c8e12f0c0e?q=80&w=400",
            shopping: "https://images.unsplash.com/photo-1578916171728-46686eac8d58?q=80&w=400",
            transport: "https://images.unsplash.com/photo-1544620347-c4fd4a3d5957?q=80&w=400",
            etc: "https://images.unsplash.com/photo-1506012787146-f92b2d7d6d96?q=80&w=400"
          };
          const coverImage = (fallbackCoverImages[category] || fallbackCoverImages["etc"]) as string;

          const displayNameParts = item.display_name.split(",");
          const name = displayNameParts[0]?.trim() || searchQuery;
          const address = displayNameParts.slice(1).map((p: string) => p.trim()).join(", ");

          return {
            name,
            address: address || item.display_name,
            lat: Number(item.lat),
            lng: Number(item.lon),
            coverImage,
            category
          };
        });
        setSearchResults(mappedResults);
      } else {
        const filtered = MOCK_SEARCH_RESULTS.filter(
          (res) =>
            res.name.toLowerCase().includes(searchQuery.toLowerCase()) ||
            res.address.toLowerCase().includes(searchQuery.toLowerCase())
        );
        setSearchResults(filtered.length > 0 ? filtered : MOCK_SEARCH_RESULTS.slice(0, 3));
      }
    } catch (err) {
      console.error("OSM Nominatim API 호출 오류, MOCK fallback 실행:", err);
      const filtered = MOCK_SEARCH_RESULTS.filter(
        (res) =>
          res.name.toLowerCase().includes(searchQuery.toLowerCase()) ||
          res.address.toLowerCase().includes(searchQuery.toLowerCase())
      );
      setSearchResults(filtered.length > 0 ? filtered : MOCK_SEARCH_RESULTS.slice(0, 3));
    } finally {
      setHasSearched(true);
      setSearching(false);
    }
  }

  function handleSelectPlace(place: SearchResult) {
    setSelectedPlace(place);
    setCategory(place.category);
  }

  const serializedMemo = selectedPlace 
    ? `[coverImage: ${selectedPlace.coverImage}]\n${customMemo}`
    : customMemo;

  return (
    <div style={{
      position: "fixed",
      inset: 0,
      backgroundColor: "rgba(0, 0, 0, 0.4)",
      backdropFilter: "blur(6px)",
      zIndex: 2000,
      display: "flex",
      alignItems: "flex-end",
      justifyContent: "center"
    }} onClick={onClose}>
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

        {/* 1. Google Maps Search Input */}
        <form onSubmit={handleSearch} style={{ display: "flex", gap: "8px", marginBottom: "20px" }}>
          <input
            type="text"
            placeholder="구글 지도 장소명 또는 주소 검색..."
            value={searchQuery}
            onChange={(e) => setSearchQuery(e.target.value)}
            style={{ flex: 1, padding: "12px", height: "46px", borderRadius: "12px", border: "1px solid var(--border)", backgroundColor: "var(--surface)", color: "var(--fg)" }}
          />
          <button type="submit" className="btn-primary" style={{ height: "46px", padding: "0 20px", borderRadius: "12px" }} disabled={searching}>
            {searching ? (
              <i className="fa-solid fa-spinner fa-spin"></i>
            ) : (
              <i className="fa-solid fa-magnifying-glass"></i>
            )}
          </button>
        </form>

        {/* 2. Google Maps Place Results List */}
        {!selectedPlace && hasSearched && (
          <div style={{ marginBottom: "20px" }}>
            <div style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", marginBottom: "8px" }}>구글맵 검색 결과 후보 ({searchResults.length})</div>
            <div style={{ display: "grid", gap: "10px", maxHeight: "220px", overflowY: "auto", paddingRight: "4px" }}>
              {searchResults.map((res, index) => (
                <div
                  key={index}
                  onClick={() => handleSelectPlace(res)}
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
                  <img src={res.coverImage} alt={res.name} style={{ width: "48px", height: "48px", objectFit: "cover", borderRadius: "10px", flexShrink: 0 }} />
                  <div style={{ overflow: "hidden" }}>
                    <h4 style={{ fontSize: "13px", fontWeight: 700, color: "var(--fg)", whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{res.name}</h4>
                    <p style={{ fontSize: "11px", color: "var(--muted)", marginTop: "2px", whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{res.address}</p>
                  </div>
                </div>
              ))}
            </div>
          </div>
        )}

        {/* 3. Confirm Details and Submit Form */}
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
                <img src={selectedPlace.coverImage} alt={selectedPlace.name} style={{ width: "70px", height: "70px", objectFit: "cover", borderRadius: "12px", flexShrink: 0 }} />
                <div style={{ overflow: "hidden" }}>
                  <span className="badge" style={{ marginBottom: "6px", fontSize: "10px" }}>{placeCategoryLabels[category as keyof typeof placeCategoryLabels] || "기타"}</span>
                  <h3 style={{ fontSize: "15px", fontWeight: 800, color: "var(--fg)", whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{selectedPlace.name}</h3>
                  <p style={{ fontSize: "11px", color: "var(--muted)", marginTop: "2px", whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{selectedPlace.address}</p>
                </div>
              </div>
            </div>

            <form className="stacked-form" action={createPlaceAction} onSubmit={onClose}>
              <input name="tripId" type="hidden" value={trip.id} />
              {redirectTo && <input name="redirectTo" type="hidden" value={redirectTo} />}
              
              {/* Hidden parameters fetched automatically from google search results */}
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
                  onChange={setCategory}
                  options={placeCategories.map((cat) => ({
                    value: cat,
                    label: placeCategoryLabels[cat]
                  }))}
                />
              </div>

              <div className="input-group">
                <label>장소 상세 메모</label>
                <textarea
                  placeholder="예: 맛있는 와규 전문 야끼니꾸 식당. 예약 필수!"
                  value={customMemo}
                  onChange={(e) => setCustomMemo(e.target.value)}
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
