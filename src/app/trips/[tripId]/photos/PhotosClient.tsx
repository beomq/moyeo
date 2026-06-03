"use client";

import { useState, type FormEvent } from "react";
import Link from "next/link";
import { PhotoUploader } from "@/components/PhotoUploader";
import { deletePhotoAction } from "@/app/deleteActions";
import type { Trip, Photo, Place, ScheduleItem, TripMember } from "@/lib/types";
import { canDownloadOriginal, groupPhotosByDate } from "@/lib/photos";
import { TripNav } from "@/components/TripNav";

type PhotosClientProps = {
  readonly trip: Trip;
  readonly photos: readonly Photo[];
  readonly places: readonly Place[];
  readonly schedules: readonly ScheduleItem[];
  readonly members: readonly TripMember[];
};

export function PhotosClient({ trip, photos, places, schedules, members }: PhotosClientProps) {
  const [isModalOpen, setIsModalOpen] = useState(false);
  const [viewMode, setViewMode] = useState<"date" | "place" | "all">("date");
  const [selectedPhoto, setSelectedPhoto] = useState<Photo | null>(null);
  const [isDownloading, setIsDownloading] = useState(false);
  const now = new Date();

  async function handleDownload(photoUrl: string, photoId: string) {
    if (isDownloading) return;
    setIsDownloading(true);
    try {
      const response = await fetch(photoUrl);
      const blob = await response.blob();
      const url = window.URL.createObjectURL(blob);
      const a = document.createElement("a");
      a.href = url;
      a.download = `trip-photo-${photoId}.jpg`;
      document.body.appendChild(a);
      a.click();
      document.body.removeChild(a);
      window.URL.revokeObjectURL(url);
    } catch (err) {
      console.error("사진 다운로드 실패:", err);
      // Fallback: Open in new window
      window.open(photoUrl, "_blank");
    } finally {
      setIsDownloading(false);
    }
  }

  // Helper to format date header nicely
  function formatDateHeader(dateStr: string): string {
    try {
      const date = new Date(dateStr);
      const mm = date.getMonth() + 1;
      const dd = date.getDate();
      return `${mm}월 ${dd}일의 추억`;
    } catch {
      return dateStr;
    }
  }

  // 1. Group by Date
  const photoGroups = groupPhotosByDate(photos);

  // 2. Group by Place
  const photosByPlace = new Map<string, Photo[]>();
  photos.forEach((photo) => {
    const placeId = photo.placeId || "unassociated";
    const placeName = places.find((p) => p.id === placeId)?.name || "장소 미지정";
    const group = photosByPlace.get(placeName) || [];
    group.push(photo);
    photosByPlace.set(placeName, group);
  });

  function renderPhotoItem(photo: Photo) {
    const hasOriginal = canDownloadOriginal(photo, now);
    return (
      <div className="gallery-item" key={photo.id} style={{ position: "relative", aspectRatio: "1/1", overflow: "hidden", borderRadius: "8px" }}>
        <img
          src={photo.thumbnailUrl}
          alt="여행 사진"
          onClick={() => setSelectedPhoto(photo)}
          style={{ cursor: "pointer", width: "100%", height: "100%", objectFit: "cover" }}
        />
        
        {hasOriginal && (
          <span className="tier-badge" style={{ position: "absolute", bottom: "4px", left: "4px", right: "auto", fontSize: "8px", padding: "2px 4px" }}>
            Original
          </span>
        )}

        {/* Uploader indicator */}
        <span className="tier-badge" style={{ position: "absolute", bottom: "4px", right: "4px", left: "auto", background: "rgba(0, 0, 0, 0.6)", color: "#fff", fontSize: "8px", padding: "2px 6px", borderRadius: "4px" }}>
          {members.find((m) => m.id === photo.uploadedBy)?.name ?? "멤버"}
        </span>

        {/* Floating Delete Icon */}
        <form
          action={deletePhotoAction}
          onSubmit={(event: FormEvent<HTMLFormElement>) => {
            if (!confirm("이 사진을 정말 삭제하시겠습니까?")) {
              event.preventDefault();
            }
          }}
          style={{ position: "absolute", top: "4px", right: "4px" }}
        >
          <input name="tripId" type="hidden" value={trip.id} />
          <input name="id" type="hidden" value={photo.id} />
          <button
            type="submit"
            style={{
              background: "rgba(0, 0, 0, 0.5)",
              border: "none",
              borderRadius: "50%",
              width: "24px",
              height: "24px",
              display: "flex",
              alignItems: "center",
              justifyContent: "center",
              color: "white",
              cursor: "pointer"
            }}
          >
            <i className="fa-regular fa-trash-can" style={{ fontSize: "11px" }}></i>
          </button>
        </form>
      </div>
    );
  }

  return (
    <div style={{ paddingBottom: "120px" }}>
      <header className="page-header glass" style={{ display: "flex", justifyContent: "space-between", alignItems: "center", padding: "16px 20px" }}>
        <h2 style={{ fontSize: "18px", fontWeight: 800, margin: 0 }}>추억 저장소</h2>
        <button
          onClick={() => {
            alert("전체 고화질 다운로드가 시작됩니다. (데모)");
          }}
          className="text-accent font-bold"
          style={{ fontSize: "14px", border: "none", backgroundColor: "transparent", cursor: "pointer" }}
        >
          <i className="fa-solid fa-download"></i> 전체 다운로드
        </button>
      </header>

      {/* View switcher tabs */}
      <div 
        style={{ 
          padding: "12px 16px", 
          borderBottom: "1px solid var(--border)", 
          backgroundColor: "var(--surface)" 
        }}
      >
        <div 
          style={{ 
            display: "grid", 
            gridTemplateColumns: "1fr 1fr 1fr", 
            background: "var(--bg)", 
            padding: "4px", 
            borderRadius: "14px", 
            gap: "4px" 
          }}
        >
          <button
            onClick={() => setViewMode("date")}
            style={{
              padding: "10px",
              borderRadius: "10px",
              fontSize: "13px",
              fontWeight: 700,
              border: "none",
              cursor: "pointer",
              transition: "all 0.25s cubic-bezier(0.4, 0, 0.2, 1)",
              backgroundColor: viewMode === "date" ? "var(--surface)" : "transparent",
              color: viewMode === "date" ? "var(--accent)" : "var(--muted)",
              boxShadow: viewMode === "date" ? "0 4px 12px rgba(0, 0, 0, 0.05)" : "none"
            }}
          >
            📅 날짜별
          </button>
          <button
            onClick={() => setViewMode("place")}
            style={{
              padding: "10px",
              borderRadius: "10px",
              fontSize: "13px",
              fontWeight: 700,
              border: "none",
              cursor: "pointer",
              transition: "all 0.25s cubic-bezier(0.4, 0, 0.2, 1)",
              backgroundColor: viewMode === "place" ? "var(--surface)" : "transparent",
              color: viewMode === "place" ? "var(--accent)" : "var(--muted)",
              boxShadow: viewMode === "place" ? "0 4px 12px rgba(0, 0, 0, 0.05)" : "none"
            }}
          >
            📍 장소별
          </button>
          <button
            onClick={() => setViewMode("all")}
            style={{
              padding: "10px",
              borderRadius: "10px",
              fontSize: "13px",
              fontWeight: 700,
              border: "none",
              cursor: "pointer",
              transition: "all 0.25s cubic-bezier(0.4, 0, 0.2, 1)",
              backgroundColor: viewMode === "all" ? "var(--surface)" : "transparent",
              color: viewMode === "all" ? "var(--accent)" : "var(--muted)",
              boxShadow: viewMode === "all" ? "0 4px 12px rgba(0, 0, 0, 0.05)" : "none"
            }}
          >
            🖼️ 전체 보기
          </button>
        </div>
      </div>

      <div className="photo-feed" style={{ padding: "16px 0" }}>
        {photos.length === 0 ? (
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
              <i className="fa-regular fa-images"></i>
            </div>
            <h3 style={{ fontSize: "15px", fontWeight: 800, color: "var(--fg)", marginBottom: "6px" }}>
              공유된 사진이 없습니다
            </h3>
            <p style={{ fontSize: "12px", color: "var(--muted)", lineHeight: "1.5", margin: 0 }}>
              우측 하단 카메라 버튼을 눌러<br />첫 번째 추억을 공유해보세요!
            </p>
          </div>
        ) : (
          viewMode === "date" ? (
            [...photoGroups.entries()].map(([date, groupedPhotos]) => (
              <div key={date} style={{ marginBottom: "24px" }}>
                <div className="group-header" style={{ padding: "0 16px 8px", display: "flex", justifyContent: "space-between", alignItems: "center" }}>
                  <div className="group-title" style={{ fontSize: "14px", fontWeight: 800 }}>{formatDateHeader(date)}</div>
                  <div className="group-count" style={{ fontSize: "12px", color: "var(--muted)" }}>{groupedPhotos.length}장</div>
                </div>
                
                <div className="gallery-grid" style={{ display: "grid", gridTemplateColumns: "repeat(3, 1fr)", gap: "4px", padding: "0 16px" }}>
                  {groupedPhotos.map((photo) => renderPhotoItem(photo))}
                </div>
              </div>
            ))
          ) : viewMode === "place" ? (
            [...photosByPlace.entries()].map(([placeName, groupedPhotos]) => (
              <div key={placeName} style={{ marginBottom: "24px" }}>
                <div className="group-header" style={{ padding: "0 16px 8px", display: "flex", justifyContent: "space-between", alignItems: "center" }}>
                  <div className="group-title" style={{ fontSize: "14px", fontWeight: 800 }}>{placeName}</div>
                  <div className="group-count" style={{ fontSize: "12px", color: "var(--muted)" }}>{groupedPhotos.length}장</div>
                </div>
                
                <div className="gallery-grid" style={{ display: "grid", gridTemplateColumns: "repeat(3, 1fr)", gap: "4px", padding: "0 16px" }}>
                  {groupedPhotos.map((photo) => renderPhotoItem(photo))}
                </div>
              </div>
            ))
          ) : (
            <div className="gallery-grid" style={{ display: "grid", gridTemplateColumns: "repeat(3, 1fr)", gap: "4px", padding: "0 16px" }}>
              {photos.map((photo) => renderPhotoItem(photo))}
            </div>
          )
        )}
      </div>

      {/* Floating Add Photo Button */}
      <button
        onClick={() => setIsModalOpen(true)}
        className="btn-fab"
        style={{ bottom: "100px", right: "24px" }}
        aria-label="사진 추가"
      >
        <i className="fa-solid fa-camera"></i>
      </button>

      {/* Add Photo Slide-up Modal */}
      {isModalOpen && (
        <div style={{
          position: "fixed",
          inset: 0,
          backgroundColor: "rgba(0, 0, 0, 0.4)",
          backdropFilter: "blur(4px)",
          zIndex: 2000,
          display: "flex",
          alignItems: "flex-end",
          justifyContent: "center"
        }} onClick={() => setIsModalOpen(false)}>
          <div
            className="mobile-frame"
            style={{
              background: "var(--bg)",
              width: "100%",
              borderTopLeftRadius: "24px",
              borderTopRightRadius: "24px",
              padding: "24px",
              boxShadow: "0 -8px 32px rgba(0,0,0,0.15)",
              maxHeight: "85vh",
              overflowY: "auto",
              paddingBottom: "40px"
            }}
            onClick={(e) => e.stopPropagation()}
          >
            <div className="flex justify-between items-center mb-4">
              <h2 style={{ fontSize: "20px" }}>사진 등록하기 📸</h2>
              <button onClick={() => setIsModalOpen(false)} style={{ fontSize: "20px", color: "var(--muted)" }}>
                <i className="fa-solid fa-xmark"></i>
              </button>
            </div>

            <div style={{ marginTop: "12px" }}>
              <PhotoUploader
                tripId={trip.id}
                places={places}
                schedules={schedules}
              />
            </div>
          </div>
        </div>
      )}

      {/* Photo Lightbox (Modal Detail + Download) */}
      {selectedPhoto && (
        <div style={{
          position: "fixed",
          inset: 0,
          backgroundColor: "rgba(0, 0, 0, 0.9)",
          backdropFilter: "blur(8px)",
          zIndex: 3000,
          display: "flex",
          flexDirection: "column",
          alignItems: "center",
          justifyContent: "center",
          padding: "20px"
        }} onClick={() => setSelectedPhoto(null)}>
          
          {/* Close button */}
          <button 
            onClick={() => setSelectedPhoto(null)}
            style={{ position: "absolute", top: "24px", right: "24px", fontSize: "28px", color: "white", background: "none", border: "none", cursor: "pointer", zIndex: 10 }}
            aria-label="닫기"
          >
            <i className="fa-solid fa-xmark"></i>
          </button>

          {/* Main Image View */}
          <div 
            style={{ position: "relative", width: "100%", height: "70vh", display: "flex", alignItems: "center", justifyContent: "center" }}
            onClick={(e) => e.stopPropagation()}
          >
            <img
              src={selectedPhoto.originalUrl || selectedPhoto.compressedUrl}
              alt="확대 사진"
              style={{ maxHeight: "100%", maxWidth: "100%", objectFit: "contain", borderRadius: "16px", boxShadow: "0 20px 50px rgba(0,0,0,0.6)" }}
            />
          </div>

          {/* Action buttons (Download) */}
          <div 
            style={{ marginTop: "24px", display: "flex", gap: "12px" }} 
            onClick={(e) => e.stopPropagation()}
          >
            <button
              onClick={() => handleDownload(selectedPhoto.originalUrl || selectedPhoto.compressedUrl, selectedPhoto.id)}
              disabled={isDownloading}
              style={{
                border: "none",
                cursor: isDownloading ? "not-allowed" : "pointer",
                display: "flex",
                alignItems: "center",
                gap: "8px",
                padding: "14px 28px",
                borderRadius: "16px",
                fontSize: "14px",
                fontWeight: 800,
                color: "white",
                backgroundColor: isDownloading ? "var(--muted)" : "var(--accent)",
                boxShadow: "0 8px 20px rgba(0,0,0,0.3)",
                transition: "all 0.2s ease"
              }}
            >
              {isDownloading ? (
                <>
                  <i className="fa-solid fa-spinner fa-spin"></i> 다운로드 중...
                </>
              ) : (
                <>
                  <i className="fa-solid fa-download"></i> 사진 다운로드
                </>
              )}
            </button>
          </div>
        </div>
      )}

      <TripNav tripId={trip.id} />
    </div>
  );
}
