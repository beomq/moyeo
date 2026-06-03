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
  const photoGroups = groupPhotosByDate(photos);
  const now = new Date();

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

      <div className="photo-feed">
        {photoGroups.size === 0 ? (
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
          [...photoGroups.entries()].map(([date, groupedPhotos]) => (
            <div key={date}>
              <div className="group-header">
                <div className="group-title">{formatDateHeader(date)}</div>
                <div className="group-count">{groupedPhotos.length}장</div>
              </div>
              
              <div className="gallery-grid">
                {groupedPhotos.map((photo) => {
                  const hasOriginal = canDownloadOriginal(photo, now);
                  return (
                    <div className="gallery-item" key={photo.id} style={{ position: "relative" }}>
                      <img
                        src={photo.thumbnailUrl}
                        alt="여행 사진"
                        onClick={() => {
                          const targetUrl = photo.originalUrl && hasOriginal ? photo.originalUrl : photo.compressedUrl;
                          window.open(targetUrl);
                        }}
                        style={{ cursor: "pointer", width: "100%", height: "100%", objectFit: "cover" }}
                      />
                      
                      {hasOriginal && (
                        <span className="tier-badge" style={{ position: "absolute", bottom: "4px", left: "4px", right: "auto" }}>
                          Original
                        </span>
                      )}

                      {/* Uploader indicator */}
                      <span className="tier-badge" style={{ position: "absolute", bottom: "4px", right: "4px", left: "auto", background: "rgba(0, 0, 0, 0.6)", color: "#fff", fontSize: "8px", padding: "2px 6px", borderRadius: "4px" }}>
                        올린이: {members.find((m) => m.id === photo.uploadedBy)?.name ?? "멤버"}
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
                })}
              </div>
            </div>
          ))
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
              <h2 style={{ fontSize: "20px" }}>추억 업로드하기 📸</h2>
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

      <TripNav tripId={trip.id} />
    </div>
  );
}
