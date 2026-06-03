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

function optionalSelectValue(formData: FormData, key: string): string | null {
  const value = formData.get(key);
  return typeof value === "string" && value.length > 0 ? value : null;
}

function firstSelectedFile(formData: FormData): File | null {
  const value = formData.get("photo");
  return value instanceof File && value.size > 0 ? value : null;
}

export function PhotoUploader({ tripId, places, schedules }: PhotoUploaderProps) {
  const [status, setStatus] = useState<UploadStatus>({ kind: "idle" });
  const [placeId, setPlaceId] = useState("");
  const [scheduleId, setScheduleId] = useState("");

  async function uploadPhoto(formData: FormData): Promise<void> {
    const file = firstSelectedFile(formData);
    if (file === null) {
      setStatus({ kind: "error", message: "업로드할 사진을 선택해주세요." });
      return;
    }
    const supabase = createSupabaseBrowserClient();
    if (supabase === null) {
      setStatus({ kind: "error", message: "Supabase 환경변수가 없어 데모 모드에서는 업로드를 실행하지 않습니다." });
      return;
    }
    setStatus({ kind: "working", message: "EXIF를 먼저 읽고 사진을 변환하는 중입니다." });
    const prepared = await preparePhotoUpload({ tripId, file, uploadedAt: new Date() });
    const bucket = supabase.storage.from("trip-assets");
    const originalPath = pathForKind(prepared.plan, "original");
    const compressedPath = pathForKind(prepared.plan, "compressed");
    const thumbnailPath = pathForKind(prepared.plan, "thumbnail");
    const uploadTargets = [
      { path: originalPath, blob: prepared.variants.original, contentType: file.type || "application/octet-stream" },
      { path: compressedPath, blob: prepared.variants.compressed, contentType: "image/webp" },
      { path: thumbnailPath, blob: prepared.variants.thumbnail, contentType: "image/webp" }
    ] as const;
    async function cleanupUploadedObjects(paths: readonly string[]): Promise<string | null> {
      if (paths.length === 0) {
        return null;
      }
      const { error } = await bucket.remove([...paths]);
      return error?.message ?? null;
    }
    setStatus({ kind: "working", message: "원본, 압축본, 썸네일을 Storage에 업로드하는 중입니다." });
    const uploads = await Promise.all(
      uploadTargets.map((target) => bucket.upload(target.path, target.blob, { contentType: target.contentType, upsert: false }))
    );
    const successfulPaths = uploadTargets.flatMap((target, index) => (uploads[index]?.error === null ? [target.path] : []));
    const failedUpload = uploads.find((result) => result.error !== null);
    if (failedUpload !== undefined) {
      await cleanupUploadedObjects(successfulPaths);
      setStatus({ kind: "error", message: failedUpload.error?.message ?? "Storage 업로드에 실패했습니다." });
      return;
    }
    const { data: userData, error: userError } = await supabase.auth.getUser();
    if (userError !== null || userData.user === null) {
      const cleanupMessage = await cleanupUploadedObjects(successfulPaths);
      setStatus({ kind: "error", message: cleanupMessage === null ? "로그인한 사용자만 사진을 업로드할 수 있습니다." : `로그인 확인 실패 후 업로드 정리도 실패했습니다: ${cleanupMessage}` });
      return;
    }
    const { error } = await supabase.from("photos").insert({
      id: prepared.plan.photoId,
      trip_id: tripId,
      place_id: optionalSelectValue(formData, "placeId"),
      schedule_id: optionalSelectValue(formData, "scheduleId"),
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
      const cleanupMessage = await cleanupUploadedObjects(successfulPaths);
      setStatus({ kind: "error", message: cleanupMessage === null ? error.message : `${error.message} 업로드 정리 실패: ${cleanupMessage}` });
      return;
    }
    setStatus({ kind: "success", message: "사진 3종 업로드와 DB 저장이 완료되었습니다." });
  }

  return (
    <form className="stacked-form upload-form" action={uploadPhoto}>
      <label>
        사진 파일
        <input name="photo" type="file" accept="image/*,.heic,.heif" required style={{ display: "block", marginTop: "4px" }} />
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
              ...places.map((p) => ({ value: p.id, label: p.name }))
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
              ...schedules.map((s) => ({ value: s.id, label: s.title }))
            ]}
          />
        </div>
      </label>
      <button className="button button--dark" type="submit" style={{ width: "100%", padding: "14px", borderRadius: "14px", fontWeight: 700 }}>사진 등록하기</button>
      {status.kind === "idle" ? null : <p className={`upload-status upload-status--${status.kind}`}>{status.message}</p>}
    </form>
  );
}
