"use client";

import { useState } from "react";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";
import { preparePhotoUpload } from "@/lib/photoPipeline";
import type { PhotoVariantKind, PhotoUploadPlan } from "@/lib/photoUploadPlan";
import type { Place, ScheduleItem } from "@/lib/types";
import { CustomSelect } from "./CustomSelect";

type UploadStatus =
  | { readonly kind: "idle" }
  | { readonly kind: "working"; readonly message: string }
  | { readonly kind: "success"; readonly message: string }
  | { readonly kind: "error"; readonly message: string };

type PhotoUploaderProps = {
  readonly tripId: string;
  readonly places: readonly Place[];
  readonly schedules: readonly ScheduleItem[];
};

class PhotoUploadError extends Error {
  constructor(readonly code: string) {
    super(code);
    this.name = "PhotoUploadError";
  }
}

function pathForKind(plan: PhotoUploadPlan, kind: PhotoVariantKind): string {
  const variant = plan.paths.find((candidate) => candidate.kind === kind);
  if (variant === undefined) {
    throw new PhotoUploadError(`missing_${kind}_path`);
  }
  return variant.path;
}

export function PhotoUploader({ tripId, places, schedules }: PhotoUploaderProps) {
  const [status, setStatus] = useState<UploadStatus>({ kind: "idle" });
  const [placeId, setPlaceId] = useState("");
  const [scheduleId, setScheduleId] = useState("");
  const [photoFiles, setPhotoFiles] = useState<File[]>([]);

  async function handleUpload(e: React.FormEvent) {
    e.preventDefault();
    if (photoFiles.length === 0) {
      setStatus({ kind: "error", message: "업로드할 사진을 선택해주세요." });
      return;
    }
    const supabase = createSupabaseBrowserClient();
    if (supabase === null) {
      setStatus({ kind: "error", message: "Supabase 설정이 없어 업로드를 실행할 수 없습니다." });
      return;
    }

    setStatus({ kind: "working", message: `0 / ${photoFiles.length} 업로드 시작 중...` });
    try {
      const bucket = supabase.storage.from("trip-assets");
      const { data: userData, error: userError } = await supabase.auth.getUser();
      if (userError !== null || userData.user === null) {
        setStatus({ kind: "error", message: "로그인한 사용자만 사진을 업로드할 수 있습니다." });
        return;
      }

      for (let i = 0; i < photoFiles.length; i++) {
        const file = photoFiles[i];
        if (!file) continue;

        setStatus({ kind: "working", message: `${i + 1} / ${photoFiles.length} 이미지 변환 중...` });
        const prepared = await preparePhotoUpload({ tripId, file, uploadedAt: new Date() });
        const originalPath = pathForKind(prepared.plan, "original");
        const compressedPath = pathForKind(prepared.plan, "compressed");
        const thumbnailPath = pathForKind(prepared.plan, "thumbnail");

        setStatus({ kind: "working", message: `${i + 1} / ${photoFiles.length} 스토리지 업로드 중...` });
        await Promise.all([
          bucket.upload(originalPath, prepared.variants.original, { contentType: file.type || "application/octet-stream", upsert: true }),
          bucket.upload(compressedPath, prepared.variants.compressed, { contentType: "image/webp", upsert: true }),
          bucket.upload(thumbnailPath, prepared.variants.thumbnail, { contentType: "image/webp", upsert: true })
        ]);

        setStatus({ kind: "working", message: `${i + 1} / ${photoFiles.length} 데이터베이스 기록 중...` });
        const { error } = await supabase.from("photos").insert({
          id: prepared.plan.photoId,
          trip_id: tripId,
          place_id: placeId || null,
          schedule_id: scheduleId || null,
          uploaded_by: userData.user.id,
          thumbnail_url: thumbnailPath,
          compressed_url: compressedPath,
          original_url: originalPath,
          original_expires_at: prepared.plan.originalExpiresAt.toISOString(),
          taken_at: (prepared.exif.takenAt ?? new Date()).toISOString(),
          file_size: file.size,
          width: prepared.variants.width,
          height: prepared.variants.height
        });

        if (error !== null) {
          throw error;
        }
      }

      setStatus({ kind: "success", message: `사진 ${photoFiles.length}장 업로드와 DB 저장이 완료되었습니다.` });
      setPhotoFiles([]);
    } catch (err: any) {
      console.error(err);
      setStatus({ kind: "error", message: err.message || "사진 업로드 중 알 수 없는 에러가 발생했습니다." });
    }
  }

  return (
    <form className="stacked-form upload-form" onSubmit={handleUpload}>
      <label style={{ display: "block", marginBottom: "16px" }}>
        사진 파일 선택
        <input 
          id="photo-uploader-input"
          type="file" 
          accept="image/*,.heic,.heif" 
          multiple
          onChange={(e) => {
            if (e.target.files) {
              setPhotoFiles(Array.from(e.target.files));
            }
          }}
          style={{ display: "none" }} 
        />
        
        <label 
          htmlFor="photo-uploader-input"
          style={{
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            gap: "8px",
            padding: "14px",
            borderRadius: "14px",
            border: "1.5px dashed var(--accent)",
            backgroundColor: "var(--accent-subtle)",
            color: "var(--accent)",
            fontWeight: 700,
            cursor: "pointer",
            textAlign: "center",
            marginTop: "6px"
          }}
        >
          <i className="fa-solid fa-images" style={{ fontSize: "16px" }}></i>
          {photoFiles.length > 0 ? `선택된 사진 변경 (${photoFiles.length}장)` : "사진 갤러리에서 선택하기"}
        </label>

        {photoFiles.length > 0 && (
          <div style={{ 
            marginTop: "10px", 
            maxHeight: "120px", 
            overflowY: "auto", 
            fontSize: "12px", 
            color: "var(--muted)", 
            padding: "10px", 
            backgroundColor: "var(--surface)", 
            border: "1px solid var(--border)", 
            borderRadius: "10px" 
          }}>
            <div style={{ fontWeight: "bold", marginBottom: "4px", color: "var(--fg)" }}>선택된 파일 목록 ({photoFiles.length}장):</div>
            {photoFiles.map((file, idx) => (
              <div key={idx} style={{ textOverflow: "ellipsis", overflow: "hidden", whiteSpace: "nowrap" }}>
                • {file.name} ({(file.size / 1024 / 1024).toFixed(2)} MB)
              </div>
            ))}
          </div>
        )}
      </label>

      <label style={{ display: "block", marginTop: "12px" }}>
        장소 태그
        <div style={{ marginTop: "4px" }}>
          <CustomSelect
            name="placeId"
            value={placeId}
            onChange={setPlaceId}
            options={[
              { value: "", label: "장소 없음" },
              ...places.filter((p) => !p.isWishlist).map((p) => ({ value: p.id, label: p.name }))
            ]}
          />
        </div>
      </label>
      
      <label style={{ display: "block", marginTop: "12px", marginBottom: "16px" }}>
        일정 태그
        <div style={{ marginTop: "4px" }}>
          <CustomSelect
            name="scheduleId"
            value={scheduleId}
            onChange={setScheduleId}
            options={[
              { value: "", label: "일정 없음" },
              ...schedules.filter((s) => s.status === "confirmed").map((s) => ({ value: s.id, label: s.title }))
            ]}
          />
        </div>
      </label>

      <button 
        className="button button--dark" 
        type="submit" 
        style={{ width: "100%", padding: "14px", borderRadius: "14px", fontWeight: 700 }}
        disabled={photoFiles.length === 0}
      >
        {photoFiles.length > 0 ? `사진 ${photoFiles.length}장 업로드 공유` : "업로드할 사진을 선택하세요"}
      </button>

      {status.kind === "idle" ? null : (
        <p className={`upload-status upload-status--${status.kind}`} style={{ marginTop: "12px" }}>
          {status.kind === "working" && <i className="fa-solid fa-spinner fa-spin" style={{ marginRight: "6px" }}></i>}
          {status.message}
        </p>
      )}
    </form>
  );
}
