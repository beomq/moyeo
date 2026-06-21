"use client";

import { useState } from "react";
import Link from "next/link";
import { deletePlaceAction } from "@/app/deleteActions";
import type { Trip, Place, Expense, Photo, ScheduleItem } from "@/lib/types";
import { placeCategoryLabels } from "@/lib/constants";
import { TripNav } from "@/components/TripNav";
import { AddPlaceModal } from "./AddPlaceModal";

function currencySymbol(currency: string): string {
  return currency === "JPY" ? "¥" : currency === "USD" ? "$" : "₩";
}

type PlacesClientProps = {
  readonly trip: Trip;
  readonly places: readonly Place[];
  readonly expenses: readonly Expense[];
  readonly photos: readonly Photo[];
  readonly schedules: readonly ScheduleItem[];
};

export function PlacesClient({ trip, places, expenses, photos, schedules }: PlacesClientProps) {
  const firstPlace = places.at(0);
  const [selectedPlaceId, setSelectedPlaceId] = useState<string>(
    firstPlace === undefined ? "" : firstPlace.id
  );
  const [isModalOpen, setIsModalOpen] = useState(false);

  const selectedPlace = places.find((p) => p.id === selectedPlaceId);

  // Parse place memo and cover image from memo field
  function parsePlaceMemo(memo: string) {
    if (memo && memo.startsWith("[coverImage:")) {
      const match = memo.match(/^\[coverImage: ([^\]]+)\]\n?([\s\S]*)/);
      if (match) {
        return {
          coverImage: match[1],
          memoText: match[2]
        };
      }
    }
    return {
      coverImage: "https://images.unsplash.com/photo-1506012787146-f92b2d7d6d96?q=80&w=800", // Fallback
      memoText: memo || ""
    };
  }

  // Find photos associated with the selected place
  const associatedPhotos = selectedPlace
    ? photos.filter((p) => p.placeId === selectedPlace.id)
    : [];

  // Default category details if category matches
  function getCategoryDetail(category: Place["category"]): string {
    return placeCategoryLabels[category] || "기타";
  }

  const memoInfo = selectedPlace ? parsePlaceMemo(selectedPlace.memo) : { coverImage: "", memoText: "" };

  // Find schedules (visits) associated with this place
  const relatedSchedules = selectedPlace
    ? schedules.filter((s) => s.placeId === selectedPlace.id)
    : [];

  return (
    <div style={{ paddingBottom: "120px" }}>
      <header className="page-header glass" style={{ display: "flex", justifyContent: "space-between", alignItems: "center", padding: "16px 20px" }}>
        <div style={{ display: "flex", alignItems: "center", gap: "16px" }}>
          <Link href={`/trips/${trip.id}`}>
            <i className="fa-solid fa-chevron-left"></i>
          </Link>
          <h2 style={{ fontSize: "18px", fontWeight: 800, margin: 0 }}>장소 상세</h2>
        </div>
      </header>

      {/* If no place exists */}
      {places.length === 0 && (
        <div className="card" style={{ 
          textAlign: "center", 
          padding: "48px 24px", 
          margin: "20px 16px", 
          borderRadius: "24px",
          border: "1px dashed var(--border)", 
          background: "var(--bg)",
          boxShadow: "none"
        }}>
          <div style={{ 
            width: "64px", 
            height: "64px", 
            borderRadius: "50%", 
            background: "var(--accent-subtle)", 
            color: "var(--accent)", 
            display: "flex", 
            alignItems: "center", 
            justifyContent: "center", 
            margin: "0 auto 16px",
            fontSize: "24px"
          }}>
            <i className="fa-solid fa-map-location-dot"></i>
          </div>
          <h3 style={{ fontSize: "15px", fontWeight: 800, color: "var(--fg)", marginBottom: "6px" }}>
            등록된 여행 장소가 없습니다
          </h3>
          <p style={{ fontSize: "12px", color: "var(--muted)", lineHeight: "1.5", margin: 0 }}>
            우측 하단 플러스(+) 버튼을 눌러<br />첫 번째 장소를 등록해보세요!
          </p>
        </div>
      )}

      {/* Place details view (Only single place details focused, no horizontal tabs bar) */}
      {selectedPlace && (
        <div>
          {/* Cover Hero Photo from Google search results */}
          <div className="place-hero">
            <Link href={`/trips/${trip.id}`} className="back-btn">
              <i className="fa-solid fa-chevron-left"></i>
            </Link>
            <img src={memoInfo.coverImage} alt={selectedPlace.name} />
          </div>

          <div className="place-content">
            <div className="flex justify-between items-start">
              <div className="place-category">
                {getCategoryDetail(selectedPlace.category)}
              </div>
              
              {/* Delete form */}
              <form action={deletePlaceAction} onSubmit={(e) => {
                if (!confirm("이 장소를 삭제하시겠습니까? 연동된 일정 등이 있을 수 있습니다.")) {
                  e.preventDefault();
                }
              }}>
                <input name="tripId" type="hidden" value={trip.id} />
                <input name="id" type="hidden" value={selectedPlace.id} />
                <button type="submit" style={{ color: "var(--danger)", padding: "4px 10px", fontSize: "12px", border: "1px solid var(--border)", borderRadius: "8px", backgroundColor: "var(--surface)", fontWeight: 700 }}>
                  <i className="fa-regular fa-trash-can"></i> 삭제
                </button>
              </form>
            </div>

            <h1 className="place-title" style={{ marginTop: "8px" }}>{selectedPlace.name}</h1>
            {selectedPlace.address && (
              <p className="text-sm text-muted mb-4">
                <i className="fa-solid fa-location-dot" style={{ marginRight: "6px" }}></i>
                {selectedPlace.address}
              </p>
            )}

            {memoInfo.memoText && (
              <div className="card" style={{ padding: "16px", marginBottom: "20px" }}>
                <div className="text-xs text-muted" style={{ fontWeight: 700, marginBottom: "4px" }}>방문 메모</div>
                <p style={{ fontSize: "14px", lineHeight: "1.6" }}>{memoInfo.memoText}</p>
              </div>
            )}

            {/* Social info sections */}
            <div className="info-section">
              <div className="section-label">포털 및 추천 정보</div>
              <div className="link-grid">
                <a href={`https://www.youtube.com/results?search_query=${encodeURIComponent(selectedPlace.name)}`} target="_blank" rel="noopener noreferrer" className="link-card youtube">
                  <i className="fa-brands fa-youtube"></i>
                  <div className="text-xs font-bold">유튜브 검색</div>
                </a>
                <a href={`https://search.naver.com/search.naver?query=${encodeURIComponent(selectedPlace.name)}`} target="_blank" rel="noopener noreferrer" className="link-card naver">
                  <i className="fa-solid fa-globe"></i>
                  <div className="text-xs font-bold">네이버 검색</div>
                </a>
              </div>
            </div>

            {/* Visit Details: grouped by schedule visits */}
            <div className="info-section">
              <div className="section-label">일정별 방문 지출 이력 ({relatedSchedules.length}회 방문)</div>
              {relatedSchedules.length > 0 ? (
                <div style={{ display: "grid", gap: "10px" }}>
                  {relatedSchedules.map((schedule) => {
                    // Find expenses associated with this visit schedule
                    const scheduleExpenses = expenses.filter((e) => e.scheduleId === schedule.id);
                    const scheduleTotal = scheduleExpenses.reduce((sum, e) => sum + e.totalAmount, 0);

                    // Parse schedule date
                    const scheduleDateStr = schedule.startAt ? (schedule.startAt.split("T")[0] ?? "").replace(/-/g, ". ") : "날짜 미지정";

                    return (
                      <div key={schedule.id} className="card" style={{ padding: "14px", marginBottom: 0 }}>
                        <div className="flex justify-between items-center" style={{ borderBottom: "1px solid var(--border)", paddingBottom: "8px", marginBottom: "8px" }}>
                          <span className="font-bold text-sm" style={{ color: "var(--accent)" }}>
                            {scheduleDateStr} 방문 건
                          </span>
                          <span className="text-xs font-bold" style={{ color: "var(--muted)" }}>
                            {schedule.title}
                          </span>
                        </div>
                        
                        {scheduleExpenses.length > 0 ? (
                          <div style={{ display: "grid", gap: "6px" }}>
                            {scheduleExpenses.map((exp) => (
                              <div key={exp.id} className="flex justify-between items-center text-xs">
                                <span>{exp.title}</span>
                                <span className="font-bold" style={{ fontFamily: "var(--font-mono)" }}>
                                  {currencySymbol(exp.currency)} {exp.totalAmount.toLocaleString()}
                                </span>
                              </div>
                            ))}
                            <div className="flex justify-between items-center text-xs" style={{ borderTop: "1px dashed var(--border)", paddingTop: "6px", marginTop: "4px", fontWeight: 700 }}>
                              <span>소계</span>
                              <span style={{ color: "var(--accent)" }}>
                                {currencySymbol(trip.baseCurrency)} {scheduleTotal.toLocaleString()}
                              </span>
                            </div>
                          </div>
                        ) : (
                          <p className="text-xs text-muted" style={{ fontStyle: "italic" }}>
                            이 일정에 등록된 경비가 없습니다.
                          </p>
                        )}
                      </div>
                    );
                  })}
                </div>
              ) : (
                <p className="text-sm text-muted" style={{ fontStyle: "italic" }}>
                  이 장소에 매핑된 일정이 아직 없습니다.
                </p>
              )}
            </div>

            {/* Photos at this place */}
            <div className="info-section">
              <div className="section-label">이 장소에서 남긴 추억</div>
              {associatedPhotos.length > 0 ? (
                <div className="photo-grid">
                  {associatedPhotos.map((photo) => (
                    <img
                      key={photo.id}
                      src={photo.thumbnailUrl}
                      alt="Place memory"
                      onClick={() => {
                        if (photo.originalUrl) window.open(photo.originalUrl);
                      }}
                      style={{ cursor: "pointer" }}
                    />
                  ))}
                </div>
              ) : (
                <div>
                  <div className="photo-grid">
                    <img src="https://images.unsplash.com/photo-1544025162-d76694265947?q=80&w=400" alt="추천 장소 사진 1" />
                    <img src="https://images.unsplash.com/photo-1555939594-58d7cb561ad1?q=80&w=400" alt="추천 장소 사진 2" />
                    <img src="https://images.unsplash.com/photo-1514326640560-7d063ef2aed5?q=80&w=400" alt="추천 장소 사진 3" />
                  </div>
                  <Link href={`/trips/${trip.id}/photos`} className="btn-secondary mt-4" style={{ display: "block", textDecoration: "none", textAlign: "center", fontWeight: 700 }}>
                    <i className="fa-solid fa-camera"></i> 사진 등록하러 가기
                  </Link>
                </div>
              )}
            </div>
          </div>
        </div>
      )}

      {/* Floating Add Button */}
      <button
        onClick={() => setIsModalOpen(true)}
        className="btn-fab"
        style={{ bottom: "100px", right: "24px" }}
        aria-label="장소 추가"
      >
        <i className="fa-solid fa-plus"></i>
      </button>

      {/* Add Place Modal */}
      {isModalOpen ? <AddPlaceModal trip={trip} onClose={() => setIsModalOpen(false)} /> : null}

      <TripNav tripId={trip.id} />
    </div>
  );
}
