"use client";

import { useState, useEffect } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { createEqualExpenseAction, updateScheduleAction } from "@/app/actions";
import type { Trip, Place, ScheduleItem, Expense, TripMember, Photo } from "@/lib/types";
import { CustomDialog } from "@/components/CustomDialog";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";
import { preparePhotoUpload } from "@/lib/photoPipeline";
import { buildLocalDateTimeWithOffset, isTimeUnspecifiedDateTime, localDateStringFromDateTime } from "@/lib/scheduleDateTime";

type ScheduleDetailClientProps = {
  readonly trip: Trip;
  readonly schedule: ScheduleItem;
  readonly places: readonly Place[];
  readonly expenses: readonly Expense[];
  readonly members: readonly TripMember[];
  readonly allSchedules: readonly ScheduleItem[];
  readonly photos: readonly Photo[];
};

type LinkItem = {
  type: "youtube" | "blog";
  url: string;
  comment?: string;
};

type ScheduleMeta = {
  memo: string;
  links: LinkItem[];
};

export function ScheduleDetailClient({
  trip,
  schedule,
  places,
  expenses,
  members,
  allSchedules,
  photos
}: ScheduleDetailClientProps) {
  const router = useRouter();
  
  // Helper to parse HH:MM from ISO string
  const getIsoTimeString = (isoStr?: string | null) => {
    if (!isoStr) return "";
    try {
      const d = new Date(isoStr);
      const hh = String(d.getHours()).padStart(2, "0");
      const mm = String(d.getMinutes()).padStart(2, "0");
      if (isTimeUnspecifiedDateTime(isoStr)) return "";
      return `${hh}:${mm}`;
    } catch {
      return "";
    }
  };

  const initialMeta = (() => {
    try {
      if (schedule.description && schedule.description.startsWith("{") && schedule.description.endsWith("}")) {
        const parsed = JSON.parse(schedule.description);
        return { memo: parsed.memo || "", links: parsed.links || [] };
      }
    } catch {}
    return { memo: schedule.description || "", links: [] };
  })();

  // Local states
  const [localSchedule, setLocalSchedule] = useState<ScheduleItem>(schedule);
  const [isEditModalOpen, setIsEditModalOpen] = useState(false);
  const [editTitle, setEditTitle] = useState(localSchedule.title);
  const [editMemo, setEditMemo] = useState(initialMeta.memo);
  const [editStartTime, setEditStartTime] = useState(getIsoTimeString(localSchedule.startAt));

  const dateBase = localSchedule.startAt ? localDateStringFromDateTime(localSchedule.startAt, trip.startDate) : trip.startDate;
  const startAtValue = buildLocalDateTimeWithOffset({ date: dateBase, time: editStartTime });
  const endAtValue = null;

  const editPackedDescription = JSON.stringify({
    memo: editMemo,
    links: initialMeta.links
  });
  const [localExpenses, setLocalExpenses] = useState<Expense[]>([]);
  const [localPhotos, setLocalPhotos] = useState<Photo[]>([]);
  
  const [isLinkDrawerOpen, setIsLinkDrawerOpen] = useState(false);
  const [isExpenseDrawerOpen, setIsExpenseDrawerOpen] = useState(false);
  const [isPhotoDrawerOpen, setIsPhotoDrawerOpen] = useState(false);

  // Link Form State
  const [linkType, setLinkType] = useState<"youtube" | "blog">("youtube");
  const [linkUrl, setLinkUrl] = useState("");
  const [linkComment, setLinkComment] = useState("");

  // Exchange Rates fetch
  const [rates, setRates] = useState<Record<string, number> | null>(null);
  useEffect(() => {
    async function fetchRates() {
      try {
        const res = await fetch(`https://open.er-api.com/v6/latest/${trip.baseCurrency}`);
        if (res.ok) {
          const data = await res.json();
          if (data && data.rates) {
            setRates(data.rates);
          }
        }
      } catch (err) {
        console.error("일정상세 실시간 환율 API 호출 실패:", err);
      }
    }
    fetchRates();
  }, [trip.baseCurrency]);

  // Treasurer check
  let treasurerId = "";
  try {
    if (trip.description && trip.description.startsWith("{")) {
      const parsed = JSON.parse(trip.description);
      if (parsed.treasurerId) treasurerId = parsed.treasurerId;
    }
  } catch {}
  
  const currentUser = members[0] || { id: "u-owner", name: "여행자" };
  const hasTreasurer = treasurerId !== "";
  const isUserTreasurer = !hasTreasurer || treasurerId === currentUser.id;

  // Expense Form State
  const [expTitle, setExpTitle] = useState(schedule.title);
  const [expAmount, setExpAmount] = useState<number | "">("");
  const [expPaidBy, setExpPaidBy] = useState(members[0]?.id || "u-owner");
  const [expPaymentType, setExpPaymentType] = useState<"individual-card" | "individual-cash" | "shared-card" | "shared-cash">("individual-card");

  // Photo Form State
  const [photoFile, setPhotoFile] = useState<File | null>(null);
  const [uploadProgress, setUploadProgress] = useState("");

  // Custom Dialog state
  const [dialog, setDialog] = useState<{
    isOpen: boolean;
    type: "alert" | "confirm";
    title: string;
    message: string;
    onConfirm: () => void;
    onCancel?: () => void;
  }>({
    isOpen: false,
    type: "alert",
    title: "",
    message: "",
    onConfirm: () => {}
  });

  // Helper to open alert dialog
  function showAlertDialog(title: string, message: string, onConfirm: () => void = () => {}) {
    setDialog({
      isOpen: true,
      type: "alert",
      title,
      message,
      onConfirm: () => {
        setDialog((prev) => ({ ...prev, isOpen: false }));
        onConfirm();
      }
    });
  }

  // Helper to open confirm dialog
  function showConfirmDialog(title: string, message: string, onConfirm: () => void, onCancel: () => void = () => {}) {
    setDialog({
      isOpen: true,
      type: "confirm",
      title,
      message,
      onConfirm: () => {
        setDialog((prev) => ({ ...prev, isOpen: false }));
        onConfirm();
      },
      onCancel: () => {
        setDialog((prev) => ({ ...prev, isOpen: false }));
        onCancel();
      }
    });
  }

  // Sync expenses and photos related to this schedule
  useEffect(() => {
    const tiedExpenses = expenses.filter((e) => e.scheduleId === schedule.id);
    setLocalExpenses(tiedExpenses);
  }, [expenses, schedule.id]);

  useEffect(() => {
    const tiedPhotos = photos.filter((p) => p.scheduleId === schedule.id);
    setLocalPhotos(tiedPhotos);
  }, [photos, schedule.id]);

  // Parse Schedule description metadata
  function parseDescriptionMeta(description: string): ScheduleMeta {
    try {
      if (description.startsWith("{") && description.endsWith("}")) {
        const parsed = JSON.parse(description);
        return {
          memo: parsed.memo || "",
          links: parsed.links || []
        };
      }
    } catch {
      // Treat as plain text
    }
    return {
      memo: description || "",
      links: []
    };
  }

  const meta = parseDescriptionMeta(localSchedule.description);
  const associatedPlace = places.find((p) => p.id === localSchedule.placeId);

  // Parse place memo for background image if exists
  let placeCoverImage = "https://images.unsplash.com/photo-1542044896530-05d85be9b11a?q=80&w=800";
  if (associatedPlace && associatedPlace.memo && associatedPlace.memo.startsWith("[coverImage:")) {
    const match = associatedPlace.memo.match(/^\[coverImage: ([^\]]+)\]/);
    if (match && match[1]) {
      placeCoverImage = match[1];
    }
  }

  // Compute creator name (same index-based demo mechanism as ScheduleClient)
  const scheduleIndex = allSchedules.findIndex((s) => s.id === schedule.id);
  const creatorName = members[scheduleIndex >= 0 ? (scheduleIndex % members.length) : 0]?.name || "재석 (데모)";

  // Format Date and Time
  function formatScheduleDateTime() {
    if (!localSchedule.startAt) return { dateStr: "날짜 미지정", timeStr: "" };
    
    try {
      const start = new Date(localSchedule.startAt);
      const yyyy = start.getFullYear();
      const mm = String(start.getMonth() + 1).padStart(2, "0");
      const dd = String(start.getDate()).padStart(2, "0");
      const days = ["일", "월", "화", "수", "목", "금", "토"];
      const dayOfWeek = days[start.getDay()] || "일";
      
      const dateStr = `${yyyy}.${mm}.${dd} (${dayOfWeek})`;
      
      if (isTimeUnspecifiedDateTime(localSchedule.startAt)) {
        return { dateStr, timeStr: "시간 미지정" };
      }

      const startTimeStr = start.toLocaleTimeString("ko-KR", { hour: "2-digit", minute: "2-digit", hour12: false });
      return { dateStr, timeStr: startTimeStr };
    } catch {
      return { dateStr: "날짜 형식 오류", timeStr: "" };
    }
  }

  const { dateStr, timeStr } = formatScheduleDateTime();

  // Calculation for settlement status metrics
  const totalExpenseAmount = localExpenses.reduce((sum, e) => sum + e.totalAmount, 0);
  const unsplitExpenses = localExpenses.filter((e) => !e.settlementStatus || e.settlementStatus === "unsplit");
  const unsettledExpenses = localExpenses.filter((e) => e.settlementStatus === "unsettled");
  const settledExpenses = localExpenses.filter((e) => e.settlementStatus === "settled");

  const unsplitAmount = unsplitExpenses.reduce((sum, e) => sum + e.totalAmount, 0);
  const unsettledAmount = unsettledExpenses.reduce((sum, e) => sum + e.totalAmount, 0);
  const settledAmount = settledExpenses.reduce((sum, e) => sum + e.totalAmount, 0);

  // Add Share Link
  async function handleAddLink(e: React.FormEvent) {
    e.preventDefault();
    if (!linkUrl) {
      showAlertDialog("경고", "링크 URL을 입력해주세요.");
      return;
    }

    const currentMeta = parseDescriptionMeta(localSchedule.description);
    const newLink: LinkItem = {
      type: linkType,
      url: linkUrl.startsWith("http") ? linkUrl : `https://${linkUrl}`,
      ...(linkComment ? { comment: linkComment } : {})
    };

    const updatedMeta: ScheduleMeta = {
      memo: currentMeta.memo,
      links: [...currentMeta.links, newLink]
    };

    const serializedDesc = JSON.stringify(updatedMeta);
    
    const formData = new FormData();
    formData.append("id", localSchedule.id);
    formData.append("tripId", trip.id);
    formData.append("title", localSchedule.title);
    formData.append("description", serializedDesc);
    if (localSchedule.placeId) formData.append("placeId", localSchedule.placeId);
    if (localSchedule.startAt) formData.append("startAt", localSchedule.startAt);
    formData.append("sortOrder", String(localSchedule.sortOrder));

    try {
      await updateScheduleAction(formData);
      setLocalSchedule({ ...localSchedule, description: serializedDesc });
      setLinkUrl("");
      setLinkComment("");
      setIsLinkDrawerOpen(false);
      router.refresh();
      showAlertDialog("완료", "공유 링크가 일정에 추가되었습니다!");
    } catch (err) {
      console.error(err);
      showAlertDialog("오류", "링크를 저장하지 못했습니다.");
    }
  }

  // Remove Share Link
  function handleRemoveLink(index: number) {
    showConfirmDialog(
      "링크 삭제", 
      "이 공유 링크를 삭제하시겠습니까?", 
      async () => {
        const currentMeta = parseDescriptionMeta(localSchedule.description);
        const updatedLinks = currentMeta.links.filter((_, idx) => idx !== index);
        
        const updatedMeta: ScheduleMeta = {
          memo: currentMeta.memo,
          links: updatedLinks
        };
        const serializedDesc = JSON.stringify(updatedMeta);

        const formData = new FormData();
        formData.append("id", localSchedule.id);
        formData.append("tripId", trip.id);
        formData.append("title", localSchedule.title);
        formData.append("description", serializedDesc);
        if (localSchedule.placeId) formData.append("placeId", localSchedule.placeId);
        if (localSchedule.startAt) formData.append("startAt", localSchedule.startAt);
        formData.append("sortOrder", String(localSchedule.sortOrder));

        try {
          await updateScheduleAction(formData);
          setLocalSchedule({ ...localSchedule, description: serializedDesc });
          router.refresh();
        } catch (err) {
          console.error(err);
          showAlertDialog("오류", "링크를 삭제하지 못했습니다.");
        }
      }
    );
  }

  // Add Expense (Removed setLocalExpenses double pushing to avoid duplicates)
  async function handleAddExpense(e: React.FormEvent) {
    e.preventDefault();
    if (!expTitle || !expAmount) {
      showAlertDialog("경고", "경비 내용과 금액을 모두 입력해주세요.");
      return;
    }

    const baseAmount = Number(expAmount);
    
    const [payerType, payMethod] = expPaymentType.split("-") as ["shared" | "individual", "card" | "cash"];
    const packedMemo = JSON.stringify({
      note: "",
      payerType,
      payMethod,
      isDeposit: false
    });
    
    const formData = new FormData();
    formData.append("tripId", trip.id);
    formData.append("scheduleId", localSchedule.id);
    formData.append("title", expTitle);
    formData.append("totalAmount", String(baseAmount));
    formData.append("currency", trip.baseCurrency);
    formData.append("paidBy", expPaidBy);
    formData.append("settlementStatus", "unsplit");
    formData.append("memo", packedMemo);
    formData.append("expenseDate", dateBase);
    formData.append("fxRate", "1");

    try {
      await createEqualExpenseAction(formData);
      setExpTitle(schedule.title);
      setExpAmount("");
      setIsExpenseDrawerOpen(false);
      router.refresh();
      showAlertDialog(
        "등록 완료", 
        `경비 "${expTitle}"(₩ ${baseAmount.toLocaleString()})이 등록되었습니다!`
      );
    } catch (err) {
      console.error(err);
      showAlertDialog("오류", "경비를 등록하는 데 실패했습니다.");
    }
  }

  // Add Photo tied directly to this Schedule
  async function handleUploadPhoto(e: React.FormEvent) {
    e.preventDefault();
    if (!photoFile) {
      showAlertDialog("경고", "업로드할 사진 파일을 선택해주세요.");
      return;
    }

    const supabase = createSupabaseBrowserClient();
    if (supabase === null) {
      // Demo fallback mock photo
      const tempPhoto: Photo = {
        id: `photo-temp-${Date.now()}`,
        tripId: trip.id,
        scheduleId: localSchedule.id,
        ...(localSchedule.placeId ? { placeId: localSchedule.placeId } : {}),
        uploadedBy: members[0]?.id || "u-owner",
        thumbnailUrl: URL.createObjectURL(photoFile),
        compressedUrl: URL.createObjectURL(photoFile),
        takenAt: new Date().toISOString(),
        fileSize: photoFile.size
      };
      setLocalPhotos([...localPhotos, tempPhoto]);
      setPhotoFile(null);
      setIsPhotoDrawerOpen(false);
      showAlertDialog("데모 모드 알림", "Supabase 환경변수가 없어 데모 모드 미리보기 사진 등록이 완료되었습니다.");
      return;
    }

    setUploadProgress("EXIF 분석 및 이미지 변환 중...");
    try {
      const prepared = await preparePhotoUpload({ tripId: trip.id, file: photoFile, uploadedAt: new Date() });
      const bucket = supabase.storage.from("trip-assets");
      const originalPath = prepared.plan.paths.find(c => c.kind === "original")?.path || "";
      const compressedPath = prepared.plan.paths.find(c => c.kind === "compressed")?.path || "";
      const thumbnailPath = prepared.plan.paths.find(c => c.kind === "thumbnail")?.path || "";

      setUploadProgress("Storage 업로드 중...");
      await Promise.all([
        bucket.upload(originalPath, prepared.variants.original, { contentType: photoFile.type }),
        bucket.upload(compressedPath, prepared.variants.compressed, { contentType: "image/webp" }),
        bucket.upload(thumbnailPath, prepared.variants.thumbnail, { contentType: "image/webp" })
      ]);

      const { data: userData } = await supabase.auth.getUser();

      setUploadProgress("데이터베이스 정보 기록 중...");
      await supabase.from("photos").insert({
        id: prepared.plan.photoId,
        trip_id: trip.id,
        place_id: localSchedule.placeId || null,
        schedule_id: localSchedule.id,
        uploaded_by: userData.user?.id || members[0]?.id || "u-owner",
        thumbnail_url: thumbnailPath,
        compressed_url: compressedPath,
        original_url: originalPath,
        original_expires_at: prepared.plan.originalExpiresAt.toISOString(),
        taken_at: (prepared.exif.takenAt ?? new Date()).toISOString(),
        file_size: photoFile.size,
        width: prepared.variants.width,
        height: prepared.variants.height
      });

      setPhotoFile(null);
      setIsPhotoDrawerOpen(false);
      setUploadProgress("");
      router.refresh();
      showAlertDialog("완료", "추억 사진이 정상적으로 업로드되었습니다!");
    } catch (err: any) {
      console.error(err);
      setUploadProgress("");
      showAlertDialog("오류", `업로드 실패: ${err.message || "알 수 없는 에러"}`);
    }
  }

  // Render correct badge for Settlement status
  function getSettlementBadge(status?: "unsplit" | "unsettled" | "settled") {
    switch (status) {
      case "settled":
        return (
          <span className="badge" style={{ backgroundColor: "var(--secondary-subtle)", color: "var(--secondary)", fontSize: "10px", padding: "3px 8px" }}>
            <i className="fa-solid fa-circle-check" style={{ marginRight: "4px" }}></i>정산 완료
          </span>
        );
      case "unsettled":
        return (
          <span className="badge" style={{ backgroundColor: "oklch(95% 0.05 70)", color: "oklch(70% 0.18 70)", fontSize: "10px", padding: "3px 8px" }}>
            <i className="fa-solid fa-hourglass-half" style={{ marginRight: "4px" }}></i>송금 대기
          </span>
        );
      case "unsplit":
      default:
        return (
          <span className="badge" style={{ backgroundColor: "var(--accent-subtle)", color: "var(--accent)", fontSize: "10px", padding: "3px 8px" }}>
            <i className="fa-solid fa-receipt" style={{ marginRight: "4px" }}></i>금액 미배분
          </span>
        );
    }
  }

  return (
    <div style={{ paddingBottom: "120px" }}>
      {/* 1. Place style Hero background (Visual Round Frame Integration) */}
      <div className="place-hero" style={{ position: "relative", height: "260px" }}>
        <Link href={`/trips/${trip.id}/schedule`} className="back-btn" style={{
          position: "absolute",
          top: "20px",
          left: "20px",
          width: "40px",
          height: "40px",
          borderRadius: "50%",
          background: "rgba(255, 255, 255, 0.9)",
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          boxShadow: "0 4px 12px rgba(0,0,0,0.15)",
          zIndex: 10
        }}>
          <i className="fa-solid fa-chevron-left" style={{ color: "var(--fg)" }}></i>
        </Link>

        {/* Edit Schedule Button */}
        <button 
          onClick={() => setIsEditModalOpen(true)}
          style={{
            position: "absolute",
            top: "20px",
            right: "20px",
            width: "40px",
            height: "40px",
            borderRadius: "50%",
            background: "rgba(255, 255, 255, 0.9)",
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            boxShadow: "0 4px 12px rgba(0,0,0,0.15)",
            zIndex: 10,
            border: "none",
            cursor: "pointer"
          }}
        >
          <i className="fa-solid fa-pen-to-square" style={{ color: "var(--fg)" }}></i>
        </button>
        <img 
          src={placeCoverImage} 
          alt={localSchedule.title} 
          style={{ width: "100%", height: "100%", objectFit: "cover" }} 
        />
        <div style={{
          position: "absolute",
          inset: 0,
          background: "linear-gradient(to bottom, rgba(0,0,0,0.2) 0%, rgba(0,0,0,0.4) 100%)",
          zIndex: 1
        }}></div>
      </div>

      {/* 2. Round Content Block overlaps the image */}
      <div className="place-content" style={{
        position: "relative",
        marginTop: "-32px",
        background: "var(--bg)",
        borderTopLeftRadius: "32px",
        borderTopRightRadius: "32px",
        padding: "28px 20px",
        zIndex: 5
      }}>
        
        {/* Top Badges */}
        <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "12px" }}>
          <div className="place-category" style={{ display: "inline-flex", alignItems: "center", gap: "6px", margin: 0 }}>
            <i className="fa-solid fa-clock" style={{ fontSize: "11px" }}></i>
            {timeStr ? `${dateStr} • ${timeStr}` : dateStr}
          </div>
          <span style={{ fontSize: "12px", color: "var(--muted)", fontWeight: 700 }}>
            👤 작성자: {creatorName}
          </span>
        </div>

        {/* Schedule Title */}
        <h1 className="place-title" style={{ fontSize: "22px", fontWeight: 900, marginBottom: "8px", color: "var(--fg)" }}>
          {localSchedule.title}
        </h1>

        {associatedPlace && (
          <div style={{ marginBottom: "20px" }}>
            <Link 
              href={`/trips/${trip.id}/places?placeId=${associatedPlace.id}`}
              style={{ display: "inline-flex", alignItems: "center", gap: "6px", color: "var(--accent)", fontSize: "13px", fontWeight: 700, textDecoration: "underline" }}
            >
              <i className="fa-solid fa-location-dot"></i> {associatedPlace.name} ({associatedPlace.address || "주소 없음"})
            </Link>
          </div>
        )}

        {/* 3. Description Memo Card */}
        {meta.memo ? (
          <div className="card" style={{ padding: "16px", marginBottom: "24px", backgroundColor: "var(--surface)" }}>
            <div style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", marginBottom: "6px", textTransform: "uppercase" }}>방문 설명</div>
            <p style={{ fontSize: "14px", lineHeight: "1.6", color: "var(--fg)", whiteSpace: "pre-wrap" }}>
              {meta.memo}
            </p>
          </div>
        ) : (
          <div className="card" style={{ padding: "16px", marginBottom: "24px", textAlign: "center", color: "var(--muted)", fontSize: "13px" }}>
            등록된 상세 메모가 없습니다.
          </div>
        )}

        {/* 4. Youtube & Blog Links Section (Round UI + Drawer) */}
        <div style={{ marginBottom: "28px" }}>
          <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "12px" }}>
            <h3 style={{ fontSize: "15px", fontWeight: 800, color: "var(--fg)" }}>
              참고 정보 ({meta.links.length})
            </h3>
            <button
              onClick={() => setIsLinkDrawerOpen(!isLinkDrawerOpen)}
              style={{
                fontSize: "12px",
                fontWeight: 700,
                color: "var(--accent)",
                padding: "6px 12px",
                borderRadius: "12px",
                backgroundColor: "var(--accent-subtle)"
              }}
            >
              {isLinkDrawerOpen ? "닫기" : "+ 새 링크"}
            </button>
          </div>

          {/* Drawer Form for adding link */}
          {isLinkDrawerOpen && (
            <form onSubmit={handleAddLink} className="card" style={{ padding: "16px", marginBottom: "16px", backgroundColor: "var(--surface)", border: "2px solid var(--accent)" }}>
              <div style={{ fontSize: "13px", fontWeight: 700, marginBottom: "10px", color: "var(--fg)" }}>📌 공유할 유튜브 / 블로그 등록</div>
              <div style={{ display: "grid", gridTemplateColumns: "1fr 2fr", gap: "8px", marginBottom: "8px" }}>
                <select value={linkType} onChange={(e) => setLinkType(e.target.value as "youtube" | "blog")} style={{ padding: "10px", fontSize: "12px", borderRadius: "10px", border: "1px solid var(--border)", backgroundColor: "var(--bg)" }}>
                  <option value="youtube">유튜브</option>
                  <option value="blog">블로그</option>
                </select>
                <input
                  type="text"
                  placeholder="URL 주소를 입력해주세요"
                  value={linkUrl}
                  onChange={(e) => setLinkUrl(e.target.value)}
                  style={{ padding: "10px", fontSize: "12px", borderRadius: "10px", border: "1px solid var(--border)", backgroundColor: "var(--bg)" }}
                />
              </div>
              <input
                type="text"
                placeholder="어떤 점을 동행들과 나누고 싶나요? (코멘트 - 선택)"
                value={linkComment}
                onChange={(e) => setLinkComment(e.target.value)}
                style={{ padding: "10px", fontSize: "12px", borderRadius: "10px", border: "1px solid var(--border)", backgroundColor: "var(--bg)", width: "100%", marginBottom: "12px" }}
              />
              <button type="submit" className="btn-primary" style={{ width: "100%", padding: "10px", fontSize: "13px" }}>
                <i className="fa-solid fa-plus"></i> 공유 링크 저장하기
              </button>
            </form>
          )}

          {meta.links.length > 0 ? (
            <div style={{ display: "grid", gap: "10px" }}>
              {meta.links.map((link, idx) => (
                <div key={idx} className="card" style={{ padding: "12px 16px", marginBottom: "0", display: "flex", justifyContent: "space-between", alignItems: "center" }}>
                  <a href={link.url} target="_blank" rel="noopener noreferrer" style={{ display: "flex", alignItems: "center", gap: "12px", flex: 1, overflow: "hidden" }}>
                    <div style={{
                      backgroundColor: link.type === "youtube" ? "oklch(95% 0.02 20)" : "var(--accent-subtle)",
                      color: link.type === "youtube" ? "#FF0000" : "var(--accent)",
                      width: "36px",
                      height: "36px",
                      borderRadius: "10px",
                      display: "flex",
                      alignItems: "center",
                      justifyContent: "center",
                      fontSize: "18px",
                      flexShrink: 0
                    }}>
                      <i className={link.type === "youtube" ? "fa-brands fa-youtube" : "fa-solid fa-blog"}></i>
                    </div>
                    <div style={{ overflow: "hidden" }}>
                      <span className="font-bold text-sm" style={{ display: "block", textDecoration: "underline", color: "var(--accent)", whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>
                        {link.type === "youtube" ? "유튜브 추천 영상" : "블로그 리뷰 바로가기"}
                      </span>
                      {link.comment && <p className="text-xs text-muted" style={{ marginTop: "2px" }}>💬 {link.comment}</p>}
                    </div>
                  </a>
                  <button onClick={() => handleRemoveLink(idx)} style={{ color: "var(--danger)", opacity: 0.6, padding: "8px" }}>
                    <i className="fa-regular fa-trash-can" style={{ fontSize: "14px" }}></i>
                  </button>
                </div>
              ))}
            </div>
          ) : (
            <div className="card" style={{ padding: "20px", textAlign: "center", color: "var(--muted)", fontSize: "13px" }}>
              아직 지식 링크가 공유되지 않았습니다.
            </div>
          )}
        </div>


        {/* 6. Expenses Section */}
        <div style={{ marginBottom: "28px" }}>
          <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "12px" }}>
            <h3 style={{ fontSize: "15px", fontWeight: 800, color: "var(--fg)" }}>
              일정 지출 목록 ({localExpenses.length})
            </h3>
            <button
              onClick={() => setIsExpenseDrawerOpen(!isExpenseDrawerOpen)}
              style={{
                fontSize: "12px",
                fontWeight: 700,
                color: "var(--secondary)",
                padding: "6px 12px",
                borderRadius: "12px",
                backgroundColor: "var(--secondary-subtle)"
              }}
            >
              {isExpenseDrawerOpen ? "닫기" : "+ 경비 추가"}
            </button>
          </div>

          {/* Drawer Form for adding expense */}
          {isExpenseDrawerOpen && (
            <form onSubmit={handleAddExpense} className="card" style={{ padding: "16px", marginBottom: "16px", backgroundColor: "var(--surface)", border: "2px solid var(--secondary)" }}>
              <div style={{ fontSize: "13px", fontWeight: 700, marginBottom: "12px", color: "var(--fg)" }}>💸 간편 경비 등록 (일정 연동)</div>
              
              <div className="input-group" style={{ marginBottom: "12px" }}>
                <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>지출 내역 (일정 연동)</label>
                <input
                  type="text"
                  value={expTitle}
                  readOnly
                  style={{ padding: "10px", fontSize: "13px", borderRadius: "10px", border: "1px solid var(--border)", backgroundColor: "var(--border)", color: "var(--muted)", width: "100%" }}
                />
              </div>

              <div className="input-group" style={{ marginBottom: "12px" }}>
                <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>결제 일자 (일정 연동)</label>
                <input
                  type="date"
                  value={dateBase}
                  readOnly
                  style={{ padding: "10px", fontSize: "13px", borderRadius: "10px", border: "1px solid var(--border)", backgroundColor: "var(--border)", color: "var(--muted)", width: "100%" }}
                />
              </div>

              <div className="input-group" style={{ marginBottom: "12px" }}>
                <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>결제 방식 및 수단</label>
                <select
                  value={expPaymentType}
                  onChange={(e) => setExpPaymentType(e.target.value as any)}
                  style={{ padding: "10px", fontSize: "13px", borderRadius: "10px", border: "1px solid var(--border)", backgroundColor: "var(--bg)", width: "100%" }}
                >
                  <option value="individual-card">💳 개인돈 - 카드</option>
                  <option value="individual-cash">💵 개인돈 - 현금</option>
                  {isUserTreasurer && (
                    <>
                      <option value="shared-card">💳 공금 - 카드</option>
                      <option value="shared-cash">💵 공금 - 현금</option>
                    </>
                  )}
                </select>
              </div>

              <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: "10px", marginBottom: "16px" }}>
                <div>
                  <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>금액 (₩)</label>
                  <input
                    type="number"
                    placeholder="지출 금액"
                    value={expAmount}
                    onChange={(e) => setExpAmount(e.target.value !== "" ? Number(e.target.value) : "")}
                    style={{ padding: "10px", fontSize: "13px", borderRadius: "10px", border: "1px solid var(--border)", backgroundColor: "var(--bg)", width: "100%" }}
                  />
                </div>
                <div>
                  <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>결제자</label>
                  <select 
                    value={expPaidBy} 
                    onChange={(e) => setExpPaidBy(e.target.value)} 
                    style={{ padding: "10px", fontSize: "13px", borderRadius: "10px", border: "1px solid var(--border)", backgroundColor: "var(--bg)", width: "100%", height: "42px" }}
                  >
                    {members.map((m) => (
                      <option key={m.id} value={m.id}>{m.name}</option>
                    ))}
                  </select>
                </div>
              </div>

              <button type="submit" className="btn-primary" style={{ width: "100%", padding: "10px", background: "var(--secondary)", fontSize: "13px" }}>
                <i className="fa-solid fa-won-sign"></i> 일정 사용 경비 등록
              </button>
            </form>
          )}

          {localExpenses.length > 0 ? (
            <div style={{ display: "grid", gap: "8px" }}>
              {localExpenses.map((exp) => (
                <Link
                  key={exp.id}
                  href={`/trips/${trip.id}/expenses/${exp.id}`}
                  className="card"
                  style={{
                    padding: "14px 16px",
                    marginBottom: "0",
                    display: "flex",
                    justifyContent: "space-between",
                    alignItems: "center",
                    textDecoration: "none",
                    color: "inherit"
                  }}
                >
                  <div>
                    <div style={{ display: "flex", alignItems: "center", gap: "8px" }}>
                      <span className="text-sm font-bold">{exp.title}</span>
                      {getSettlementBadge(exp.settlementStatus)}
                    </div>
                    <p className="text-xs text-muted" style={{ marginTop: "4px" }}>
                      결제자: {members.find((m) => m.id === exp.paidBy)?.name || "지정 안 됨"}
                    </p>
                  </div>
                  <div style={{ textAlign: "right" }}>
                    <span className="font-bold text-sm" style={{ fontFamily: "var(--font-mono)", color: "var(--fg)" }}>
                      ₩ {exp.totalAmount.toLocaleString()}
                    </span>
                    <span style={{ display: "block", fontSize: "10px", color: "var(--accent)", marginTop: "2px", fontWeight: 700 }}>
                      상세 정산하기 <i className="fa-solid fa-chevron-right" style={{ fontSize: "8px" }}></i>
                    </span>
                  </div>
                </Link>
              ))}
            </div>
          ) : (
            <div className="card" style={{ padding: "20px", textAlign: "center", color: "var(--muted)", fontSize: "13px" }}>
              이 일정에 추가 등록된 경비가 없습니다.
            </div>
          )}
        </div>

        {/* 7. Photos Section (Newly added as requested!) */}
        <div style={{ marginBottom: "28px" }}>
          <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "12px" }}>
            <h3 style={{ fontSize: "15px", fontWeight: 800, color: "var(--fg)" }}>
              함께 찍은 추억 사진 ({localPhotos.length})
            </h3>
            <button
              onClick={() => setIsPhotoDrawerOpen(!isPhotoDrawerOpen)}
              style={{
                fontSize: "12px",
                fontWeight: 700,
                color: "var(--accent)",
                padding: "6px 12px",
                borderRadius: "12px",
                backgroundColor: "var(--accent-subtle)"
              }}
            >
              {isPhotoDrawerOpen ? "닫기" : "+ 사진 공유"}
            </button>
          </div>

          {/* Drawer Form for uploading photo */}
          {isPhotoDrawerOpen && (
            <form onSubmit={handleUploadPhoto} className="card" style={{ padding: "16px", marginBottom: "16px", backgroundColor: "var(--surface)", border: "2px solid var(--accent)" }}>
              <div style={{ fontSize: "13px", fontWeight: 700, marginBottom: "12px", color: "var(--fg)" }}>📸 이 일정의 추억 사진 파일 선택</div>
              
              <div className="input-group" style={{ marginBottom: "16px" }}>
                <input 
                  type="file" 
                  accept="image/*,.heic,.heif" 
                  onChange={(e) => setPhotoFile(e.target.files?.[0] || null)}
                  style={{ padding: "8px", border: "1px solid var(--border)", width: "100%", borderRadius: "10px", backgroundColor: "var(--bg)" }}
                  required
                />
              </div>

              {uploadProgress && (
                <div style={{ fontSize: "12px", color: "var(--accent)", fontWeight: "bold", marginBottom: "12px", textAlign: "center" }}>
                  <i className="fa-solid fa-spinner fa-spin"></i> {uploadProgress}
                </div>
              )}

              <button type="submit" className="btn-primary" style={{ width: "100%", padding: "10px", fontSize: "13px" }}>
                <i className="fa-solid fa-cloud-arrow-up"></i> 사진 3종 업로드 완료
              </button>
            </form>
          )}

          {localPhotos.length > 0 ? (
            <div style={{
              display: "grid",
              gridTemplateColumns: "repeat(3, 1fr)",
              gap: "8px",
              background: "var(--surface)",
              padding: "12px",
              borderRadius: "18px",
              border: "1px solid var(--border)"
            }}>
              {localPhotos.map((photo) => (
                <div key={photo.id} style={{ aspectRatio: "1", borderRadius: "12px", overflow: "hidden", position: "relative", cursor: "pointer" }} onClick={() => window.open(photo.compressedUrl)}>
                  <img 
                    src={photo.thumbnailUrl} 
                    alt="일정 추억 사진" 
                    style={{ width: "100%", height: "100%", objectFit: "cover" }}
                  />
                  <span className="tier-badge" style={{ position: "absolute", bottom: "4px", right: "4px", fontSize: "8px", backgroundColor: "rgba(0,0,0,0.6)", color: "white", padding: "1px 4px", borderRadius: "3px" }}>
                    👤 {members.find((m) => m.id === photo.uploadedBy)?.name || "멤버"}
                  </span>
                </div>
              ))}
            </div>
          ) : (
            <div className="card" style={{ padding: "20px", textAlign: "center", color: "var(--muted)", fontSize: "13px" }}>
              아직 이 일정에 추가된 추억 사진이 없습니다.<br />첫 번째 추억 사진을 공유해 보세요!
            </div>
          )}
        </div>

      </div>

      {/* Edit Schedule Modal */}
      {isEditModalOpen && (
        <div style={{
          position: "fixed",
          inset: 0,
          backgroundColor: "rgba(0, 0, 0, 0.4)",
          backdropFilter: "blur(4px)",
          zIndex: 9000,
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          padding: "20px"
        }} onClick={() => setIsEditModalOpen(false)}>
          <div 
            style={{
              backgroundColor: "var(--surface)",
              width: "100%",
              maxWidth: "360px",
              borderRadius: "24px",
              padding: "24px",
              boxShadow: "0 20px 40px rgba(0,0,0,0.15)",
              border: "1px solid var(--border)",
              position: "relative"
            }}
            onClick={(e) => e.stopPropagation()}
          >
            <button
              onClick={() => setIsEditModalOpen(false)}
              style={{
                position: "absolute",
                top: "16px",
                right: "16px",
                border: "none",
                background: "none",
                fontSize: "16px",
                color: "var(--muted)",
                cursor: "pointer"
              }}
            >
              <i className="fa-solid fa-xmark"></i>
            </button>

            <h3 style={{ fontSize: "16px", fontWeight: 900, marginBottom: "16px", color: "var(--fg)" }}>
              📝 일정 정보 수정
            </h3>

            <form className="stacked-form" action={updateScheduleAction} onSubmit={() => {
              setIsEditModalOpen(false);
              // Optimistically update local values
              setLocalSchedule(prev => ({
                ...prev,
                title: editTitle,
                startAt: startAtValue,
                endAt: endAtValue,
                description: editPackedDescription
              }));
            }}>
              <input type="hidden" name="id" value={localSchedule.id} />
              <input type="hidden" name="tripId" value={trip.id} />
              <input type="hidden" name="description" value={editPackedDescription} />
              {localSchedule.placeId && <input type="hidden" name="placeId" value={localSchedule.placeId} />}
              <input type="hidden" name="sortOrder" value={String(localSchedule.sortOrder)} />

              <div className="input-group" style={{ marginBottom: "12px" }}>
                <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>일정 제목 (장소명)</label>
                <input
                  name="title"
                  type="text"
                  value={editTitle}
                  onChange={(e) => setEditTitle(e.target.value)}
                  style={{ padding: "10px", borderRadius: "10px", border: "1px solid var(--border)", width: "100%", backgroundColor: "var(--bg)", fontSize: "13px" }}
                  required
                />
              </div>

              <div style={{ display: "grid", gridTemplateColumns: "1fr", gap: "10px", marginBottom: "12px" }}>
                <div>
                  <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>시작 시간</label>
                  <input
                    name="startAt"
                    type="time"
                    value={editStartTime}
                    onChange={(e) => setEditStartTime(e.target.value)}
                    style={{ padding: "10px", borderRadius: "10px", border: "1px solid var(--border)", width: "100%", backgroundColor: "var(--bg)", fontSize: "12px" }}
                  />
                </div>
              </div>

              <div className="input-group" style={{ marginBottom: "20px" }}>
                <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>방문 설명 (메모)</label>
                <textarea
                  value={editMemo}
                  onChange={(e) => setEditMemo(e.target.value)}
                  style={{ padding: "10px", borderRadius: "10px", border: "1px solid var(--border)", width: "100%", backgroundColor: "var(--bg)", fontSize: "12px", minHeight: "80px" }}
                />
              </div>

              <div style={{ display: "flex", gap: "8px" }}>
                <button
                  type="button"
                  className="btn-secondary"
                  onClick={() => setIsEditModalOpen(false)}
                  style={{ flex: 1, padding: "10px", fontSize: "13px" }}
                >
                  취소
                </button>
                <button
                  type="submit"
                  className="btn-primary"
                  style={{ flex: 2, padding: "10px", fontSize: "13px" }}
                >
                  수정 완료
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* Common dialog component */}
      <CustomDialog
        isOpen={dialog.isOpen}
        type={dialog.type}
        title={dialog.title}
        message={dialog.message}
        onConfirm={dialog.onConfirm}
        onCancel={dialog.onCancel}
      />
    </div>
  );
}
