"use client";

import { useState, useEffect, useRef } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { createScheduleAction, quickUpdateScheduleAction } from "@/app/actions";
import { deleteScheduleAction } from "@/app/deleteActions";
import type { Trip, Place, ScheduleItem, Expense, TripMember } from "@/lib/types";
import { buildLocalDateTimeWithOffset, isTimeUnspecifiedDateTime, localDateStringFromDateTime } from "@/lib/scheduleDateTime";
import { nextConfirmedSortOrderForDate, timelineSchedulesForDate } from "@/lib/scheduleWishlist";
import { TripNav } from "@/components/TripNav";
import { CustomSelect } from "@/components/CustomSelect";
import { CustomDialog } from "@/components/CustomDialog";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";
import { placePhotoProxyUrl, type PlaceSearchResult } from "@/lib/placeSearch";
import { usePlaceSearch } from "@/lib/usePlaceSearch";
import { placeCategoryLabels, type PlaceCategory } from "@/lib/constants";

type ScheduleClientProps = {
  readonly trip: Trip;
  readonly places: readonly Place[];
  readonly schedules: readonly ScheduleItem[];
  readonly expenses: readonly Expense[];
  readonly members: readonly TripMember[];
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

export function ScheduleClient({ trip, places, schedules, expenses, members }: ScheduleClientProps) {
  const router = useRouter();
  const dates = getDatesInRange(trip.startDate, trip.endDate);
  const [selectedDateStr, setSelectedDateStr] = useState<string>(
    dates[0] ? formatDate(dates[0]) : trip.startDate
  );
  
  // Modals status
  const [isModalOpen, setIsModalOpen] = useState(false);

  // Local state for interactive order swap
  const [localSchedules, setLocalSchedules] = useState<ScheduleItem[]>(() => [...schedules]);

  // AM/PM, Hour, Minute helper states for time picker
  const [ampm, setAmpm] = useState<string>("");
  const [hourSelect, setHourSelect] = useState<string>("");
  const [minuteSelect, setMinuteSelect] = useState<string>("");

  let derivedStartTime = "";
  if (ampm && hourSelect && minuteSelect) {
    let hh = parseInt(hourSelect);
    if (ampm === "PM" && hh < 12) hh += 12;
    if (ampm === "AM" && hh === 12) hh = 0;
    derivedStartTime = `${String(hh).padStart(2, "0")}:${minuteSelect.padStart(2, "0")}`;
  }

  const [moveDateMenuIdx, setMoveDateMenuIdx] = useState<number | null>(null);

  // 편집 모드 States
  const [isEditMode, setIsEditMode] = useState(false);
  const [editDragId, setEditDragId] = useState<string | null>(null);
  const [editOverId, setEditOverId] = useState<string | null>(null);
  const editLongPressTimer = useRef<ReturnType<typeof setTimeout> | null>(null);
  const editTouchStartPos = useRef<{ x: number; y: number } | null>(null);

  // Drag and Drop States
  const [currentUserId, setCurrentUserId] = useState<string | null>(null);
  const [draggedIndex, setDraggedIndex] = useState<number | null>(null);
  const [touchDragIndex, setTouchDragIndex] = useState<number | null>(null);
  const [touchOverIndex, setTouchOverIndex] = useState<number | null>(null);
  const longPressTimerRef = useRef<ReturnType<typeof setTimeout> | null>(null);
  const touchStartPosRef = useRef<{ x: number; y: number } | null>(null);

  // 바텀 시트 States
  const [sheetSchedule, setSheetSchedule] = useState<ScheduleItem | null>(null);
  const [sheetTitle, setSheetTitle] = useState("");
  const [sheetMemo, setSheetMemo] = useState("");
  const [sheetTime, setSheetTime] = useState("");
  const [sheetHasTime, setSheetHasTime] = useState(false);
  const [sheetSaving, setSheetSaving] = useState(false);

  useEffect(() => {
    const supabase = createSupabaseBrowserClient();
    if (supabase) {
      supabase.auth.getUser().then(({ data }) => {
        if (data?.user) {
          setCurrentUserId(data.user.id);
        }
      });
    }
  }, []);

  const isOwner = currentUserId ? members.some((m) => m.id === currentUserId && m.role === "owner") : false;

  // Form States for creating schedule (Simplified UX)
  const [formTitle, setFormTitle] = useState("");
  
  // Search Place States
  const placeSearch = usePlaceSearch();
  const [selectedSearchResult, setSelectedSearchResult] = useState<PlaceSearchResult | null>(null);

  const [placeAddress, setPlaceAddress] = useState("");
  const [placeLat, setPlaceLat] = useState<number | "">("");
  const [placeLng, setPlaceLng] = useState<number | "">("");
  const [placeCategory, setPlaceCategory] = useState("etc");

  // Custom Dialog status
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

  // Initialize local states
  useEffect(() => {
    setLocalSchedules([...schedules]);
  }, [schedules]);

  // 날짜 이동 드롭다운 바깥 클릭 시 닫기
  useEffect(() => {
    if (moveDateMenuIdx === null) return;
    function handleClickOutside() { setMoveDateMenuIdx(null); }
    document.addEventListener("click", handleClickOutside);
    return () => document.removeEventListener("click", handleClickOutside);
  }, [moveDateMenuIdx]);

  // Clean form values on modal open
  useEffect(() => {
    if (isModalOpen) {
      setFormTitle("");
      setAmpm("");
      setHourSelect("");
      setMinuteSelect("");
      placeSearch.reset();
      setSelectedSearchResult(null);
      setPlaceAddress("");
      setPlaceLat("");
      setPlaceLng("");
      setPlaceCategory("etc");
    }
  }, [isModalOpen]);

  // 편집 모드 진입 시: 스크롤 최상단 + wiggle CSS 주입
  useEffect(() => {
    if (!isEditMode) return;
    window.scrollTo({ top: 0, behavior: "instant" });
    const style = document.createElement("style");
    style.id = "edit-mode-wiggle";
    style.textContent = "@keyframes wiggle { 0%,100% { transform: rotate(-1.5deg); } 50% { transform: rotate(1.5deg); } } @keyframes fadeIn { from { opacity:0; transform:translateY(6px); } to { opacity:1; transform:translateY(0); } }";
    document.head.appendChild(style);
    return () => { document.getElementById("edit-mode-wiggle")?.remove(); };
  }, [isEditMode]);

  // 편집 모드 드래그 중 스크롤 방지 (non-passive touchmove)
  const editDragIdRef = useRef<string | null>(null);
  useEffect(() => { editDragIdRef.current = editDragId; }, [editDragId]);
  useEffect(() => {
    if (!isEditMode) return;
    function preventScroll(e: TouchEvent) {
      if (editDragIdRef.current !== null) e.preventDefault();
    }
    document.addEventListener("touchmove", preventScroll, { passive: false });
    return () => document.removeEventListener("touchmove", preventScroll);
  }, [isEditMode]);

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

  // Parse structured JSON description or fallback to plain text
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
      // JSON parse failed, treat as plain text
    }
    return {
      memo: description || "",
      links: []
    };
  }

  const filteredSchedules = timelineSchedulesForDate(localSchedules, selectedDateStr);
  const nextScheduleSortOrder = nextConfirmedSortOrderForDate(localSchedules, selectedDateStr);
  
  // Sort schedules strictly by sortOrder as requested (so swapping orders works properly)
  const sortedSchedules = [...filteredSchedules].sort((a, b) => a.sortOrder - b.sortOrder);

  function getDatesInRange(startStr: string, endStr: string): readonly Date[] {
    const datesList: Date[] = [];
    const start = new Date(startStr);
    const end = new Date(endStr);
    const curr = new Date(start);
    while (curr <= end) {
      datesList.push(new Date(curr));
      curr.setDate(curr.getDate() + 1);
    }
    return datesList;
  }

  function formatDate(date: Date): string {
    const yyyy = date.getFullYear();
    const mm = String(date.getMonth() + 1).padStart(2, "0");
    const dd = String(date.getDate()).padStart(2, "0");
    return `${yyyy}-${mm}-${dd}`;
  }

  function getDayOfWeek(date: Date): string {
    const days = ["일", "월", "화", "수", "목", "금", "토"];
    return days[date.getDay()] ?? "일";
  }

  function formatTimeRange(startIso?: string | null): string {
    if (!startIso) return "";
    const start = new Date(startIso);
    if (isTimeUnspecifiedDateTime(startIso)) {
      return "";
    }
    return start.toLocaleTimeString("ko-KR", { hour: "2-digit", minute: "2-digit", hour12: false });
  }

  // Swapping sortOrders on ▲ / ▼ buttons click
  async function handleSwapOrder(index: number, direction: "up" | "down") {
    const targetIdx = direction === "up" ? index - 1 : index + 1;
    if (targetIdx < 0 || targetIdx >= sortedSchedules.length) return;

    const currentItem = sortedSchedules[index];
    const targetItem = sortedSchedules[targetIdx];
    if (!currentItem || !targetItem) return;

    const isCreator = currentUserId === currentItem.createdBy;
    const canEditOrDelete = isOwner || isCreator;
    if (!canEditOrDelete) {
      showAlertDialog("오류", "일정 작성자 또는 방장만 순서를 변경할 수 있습니다.");
      return;
    }

    const tempOrder = currentItem.sortOrder;
    const updatedSchedules = localSchedules.map((s) => {
      if (s.id === currentItem.id) {
        return { ...s, sortOrder: targetItem.sortOrder };
      }
      if (s.id === targetItem.id) {
        return { ...s, sortOrder: tempOrder };
      }
      return s;
    });

    setLocalSchedules(updatedSchedules);

    const supabase = createSupabaseBrowserClient();
    if (supabase) {
      const { error: err1 } = await supabase
        .from("schedules")
        .update({ sort_order: targetItem.sortOrder })
        .eq("id", currentItem.id);
      const { error: err2 } = await supabase
        .from("schedules")
        .update({ sort_order: tempOrder })
        .eq("id", targetItem.id);
      if (err1 || err2) {
        console.error("DB 순서 변경 실패", err1 || err2);
      }
    }

    router.refresh();
    showAlertDialog(
      "순서 변경 완료", 
      `순서가 정상적으로 변경되었습니다.`
    );
  }

  // Shared swap logic (used by both drag-drop and touch drag)
  async function swapScheduleOrder(fromIdx: number, toIdx: number) {
    if (fromIdx === toIdx) return;
    const currentItem = sortedSchedules[fromIdx];
    const targetItem = sortedSchedules[toIdx];
    if (!currentItem || !targetItem) return;

    const isCreator = currentUserId === currentItem.createdBy;
    if (!isOwner && !isCreator) return;

    const tempOrder = currentItem.sortOrder;
    const updatedSchedules = localSchedules.map((s) => {
      if (s.id === currentItem.id) return { ...s, sortOrder: targetItem.sortOrder };
      if (s.id === targetItem.id) return { ...s, sortOrder: tempOrder };
      return s;
    });
    setLocalSchedules(updatedSchedules);

    const supabase = createSupabaseBrowserClient();
    if (supabase) {
      await supabase.from("schedules").update({ sort_order: targetItem.sortOrder }).eq("id", currentItem.id);
      await supabase.from("schedules").update({ sort_order: tempOrder }).eq("id", targetItem.id);
    }
    router.refresh();
  }

  async function handleMoveToDate(fromIdx: number, targetDateStr: string) {
    const item = sortedSchedules[fromIdx];
    if (!item) return;

    const isTimeUnspecified = isTimeUnspecifiedDateTime(item.startAt ?? "");
    let newStartAt: string;
    let newEndAt: string;

    if (isTimeUnspecified || !item.startAt) {
      newStartAt = buildLocalDateTimeWithOffset({ date: targetDateStr });
      newEndAt = newStartAt;
    } else {
      const startDate = new Date(item.startAt);
      const timeStr = `${String(startDate.getHours()).padStart(2, "0")}:${String(startDate.getMinutes()).padStart(2, "0")}`;
      newStartAt = buildLocalDateTimeWithOffset({ date: targetDateStr, time: timeStr });
      const endDate = new Date(item.endAt ?? item.startAt);
      const endTimeStr = `${String(endDate.getHours()).padStart(2, "0")}:${String(endDate.getMinutes()).padStart(2, "0")}`;
      newEndAt = buildLocalDateTimeWithOffset({ date: targetDateStr, time: endTimeStr });
    }

    const targetDateSchedules = localSchedules.filter(
      (s) => s.status === "confirmed" && localDateStringFromDateTime(s.startAt ?? "", targetDateStr) === targetDateStr && s.id !== item.id
    );
    const newSortOrder =
      targetDateSchedules.length > 0
        ? Math.max(...targetDateSchedules.map((s) => s.sortOrder)) + 1
        : 1;

    const updatedSchedules = localSchedules.map((s) =>
      s.id === item.id ? { ...s, startAt: newStartAt, endAt: newEndAt, sortOrder: newSortOrder } : s
    );
    setLocalSchedules(updatedSchedules);
    setMoveDateMenuIdx(null);

    const supabase = createSupabaseBrowserClient();
    if (supabase) {
      await supabase
        .from("schedules")
        .update({ start_at: newStartAt, end_at: newEndAt, sort_order: newSortOrder })
        .eq("id", item.id);
    }

    setSelectedDateStr(targetDateStr);
    router.refresh();
  }

  async function commitEditMove(dragId: string, overId: string) {
    const dragItem = localSchedules.find(s => s.id === dragId);
    const overItem = localSchedules.find(s => s.id === overId);
    if (!dragItem || !overItem) return;

    const fromDayStr = localDateStringFromDateTime(dragItem.startAt ?? "", trip.startDate);
    const toDayStr = localDateStringFromDateTime(overItem.startAt ?? "", trip.startDate);

    let newStartAt = dragItem.startAt ?? "";
    let newEndAt = dragItem.endAt ?? "";

    if (fromDayStr !== toDayStr) {
      const isTimeUnspecified = isTimeUnspecifiedDateTime(dragItem.startAt ?? "");
      if (isTimeUnspecified || !dragItem.startAt) {
        newStartAt = buildLocalDateTimeWithOffset({ date: toDayStr });
        newEndAt = newStartAt;
      } else {
        const sd = new Date(dragItem.startAt);
        const timeStr = `${String(sd.getHours()).padStart(2, "0")}:${String(sd.getMinutes()).padStart(2, "0")}`;
        newStartAt = buildLocalDateTimeWithOffset({ date: toDayStr, time: timeStr });
        const ed = new Date(dragItem.endAt ?? dragItem.startAt);
        const endTimeStr = `${String(ed.getHours()).padStart(2, "0")}:${String(ed.getMinutes()).padStart(2, "0")}`;
        newEndAt = buildLocalDateTimeWithOffset({ date: toDayStr, time: endTimeStr });
      }
    }

    // 대상 날짜의 기존 일정 (dragItem 제외), 정렬
    const targetDaySchedules = localSchedules
      .filter(s => s.status === "confirmed" && localDateStringFromDateTime(s.startAt ?? "", trip.startDate) === toDayStr && s.id !== dragId)
      .sort((a, b) => a.sortOrder - b.sortOrder);

    const overIdx = targetDaySchedules.findIndex(s => s.id === overId);
    const insertIdx = overIdx >= 0 ? overIdx : targetDaySchedules.length;

    const newTargetOrder = [
      ...targetDaySchedules.slice(0, insertIdx),
      { ...dragItem, startAt: newStartAt, endAt: newEndAt },
      ...targetDaySchedules.slice(insertIdx)
    ];
    const updatedTargetMap = new Map(newTargetOrder.map((s, i) => [s.id, { ...s, sortOrder: i + 1 }]));

    // 출발 날짜 재정렬 (날짜 변경된 경우)
    const updatedFromMap = new Map<string, ScheduleItem>();
    if (fromDayStr !== toDayStr) {
      localSchedules
        .filter(s => s.status === "confirmed" && localDateStringFromDateTime(s.startAt ?? "", trip.startDate) === fromDayStr && s.id !== dragId)
        .sort((a, b) => a.sortOrder - b.sortOrder)
        .forEach((s, i) => updatedFromMap.set(s.id, { ...s, sortOrder: i + 1 }));
    }

    const newLocalSchedules = localSchedules.map(s => {
      if (updatedTargetMap.has(s.id)) return updatedTargetMap.get(s.id)!;
      if (updatedFromMap.has(s.id)) return updatedFromMap.get(s.id)!;
      return s;
    });
    setLocalSchedules(newLocalSchedules);

    const supabase = createSupabaseBrowserClient();
    if (supabase) {
      const changedIds = new Set([...updatedTargetMap.keys(), ...updatedFromMap.keys()]);
      await Promise.all(Array.from(changedIds).map(id => {
        const s = newLocalSchedules.find(x => x.id === id);
        if (!s) return Promise.resolve();
        return supabase.from("schedules")
          .update({ start_at: s.startAt as string, end_at: (s.endAt ?? s.startAt) as string, sort_order: s.sortOrder })
          .eq("id", id);
      }));
    }
  }

  function handleEditCardTouchStart(e: React.TouchEvent, schedId: string) {
    const touch = e.touches[0];
    if (!touch) return;
    editTouchStartPos.current = { x: touch.clientX, y: touch.clientY };
    if (editLongPressTimer.current) clearTimeout(editLongPressTimer.current);
    editLongPressTimer.current = setTimeout(() => {
      if (navigator.vibrate) navigator.vibrate(30);
      setEditDragId(schedId);
    }, 200);
  }

  function handleEditCardTouchMove(e: React.TouchEvent) {
    const touch = e.touches[0];
    if (!touch) return;

    if (!editDragId) {
      const start = editTouchStartPos.current;
      if (start && (Math.abs(touch.clientX - start.x) > 10 || Math.abs(touch.clientY - start.y) > 10)) {
        if (editLongPressTimer.current) {
          clearTimeout(editLongPressTimer.current);
          editLongPressTimer.current = null;
        }
      }
      return;
    }

    e.preventDefault();

    const el = document.elementFromPoint(touch.clientX, touch.clientY);
    const card = el?.closest('[data-edit-sched-id]');
    if (card) {
      const overId = card.getAttribute('data-edit-sched-id');
      if (overId && overId !== editDragId) setEditOverId(overId);
    }
  }

  async function handleEditCardTouchEnd() {
    if (editLongPressTimer.current) {
      clearTimeout(editLongPressTimer.current);
      editLongPressTimer.current = null;
    }
    editTouchStartPos.current = null;

    if (editDragId && editOverId && editDragId !== editOverId) {
      await commitEditMove(editDragId, editOverId);
    }
    setEditDragId(null);
    setEditOverId(null);
  }

  // Drag & Drop handlers
  const handleDragStart = (e: React.DragEvent, index: number) => {
    const currentItem = sortedSchedules[index];
    const isCreator = currentUserId === currentItem?.createdBy;
    const canEditOrDelete = isOwner || isCreator;
    if (!canEditOrDelete) {
      e.preventDefault();
      return;
    }
    setDraggedIndex(index);
    e.dataTransfer.effectAllowed = "move";
  };

  const handleDragOver = (e: React.DragEvent) => {
    e.preventDefault();
  };

  const handleDrop = async (e: React.DragEvent, targetIndex: number) => {
    e.preventDefault();
    if (draggedIndex === null || draggedIndex === targetIndex) return;
    const currentItem = sortedSchedules[draggedIndex];
    if (!currentItem) return;
    const isCreator = currentUserId === currentItem.createdBy;
    if (!isOwner && !isCreator) return;
    await swapScheduleOrder(draggedIndex, targetIndex);
    setDraggedIndex(null);
  };

  const handleDragEnd = () => {
    setDraggedIndex(null);
  };

  // Touch long-press drag handlers
  function handleTouchStart(e: React.TouchEvent, idx: number) {
    const item = sortedSchedules[idx];
    if (!item) return;
    const isCreator = currentUserId === item.createdBy;
    if (!isOwner && !isCreator) return;

    const touch = e.touches[0];
    if (!touch) return;
    touchStartPosRef.current = { x: touch.clientX, y: touch.clientY };

    if (longPressTimerRef.current) clearTimeout(longPressTimerRef.current);
    longPressTimerRef.current = setTimeout(() => {
      if (navigator.vibrate) navigator.vibrate(60);
      setIsEditMode(true);
    }, 500);
  }

  function handleTouchMove(e: React.TouchEvent, idx: number) {
    const touch = e.touches[0];
    if (!touch) return;

    if (touchDragIndex === null) {
      const start = touchStartPosRef.current;
      if (start && (Math.abs(touch.clientX - start.x) > 8 || Math.abs(touch.clientY - start.y) > 8)) {
        if (longPressTimerRef.current) {
          clearTimeout(longPressTimerRef.current);
          longPressTimerRef.current = null;
        }
      }
      return;
    }

    e.preventDefault();

    const el = document.elementFromPoint(touch.clientX, touch.clientY);
    const card = el?.closest('[data-schedule-idx]');
    if (card) {
      const overIdx = parseInt(card.getAttribute('data-schedule-idx') ?? '-1', 10);
      if (overIdx >= 0) setTouchOverIndex(overIdx);
    }
  }

  async function handleTouchEnd() {
    if (longPressTimerRef.current) {
      clearTimeout(longPressTimerRef.current);
      longPressTimerRef.current = null;
    }
    touchStartPosRef.current = null;

    if (touchDragIndex !== null && touchOverIndex !== null && touchDragIndex !== touchOverIndex) {
      await swapScheduleOrder(touchDragIndex, touchOverIndex);
    }
    setTouchDragIndex(null);
    setTouchOverIndex(null);
  }

  const prefix = trip.title.replace(/\s*여행\s*$/, "").trim();

  async function handleSearchPlace(event: React.FormEvent) {
    event.preventDefault();
    setSelectedSearchResult(null);
    await placeSearch.search(prefix);
  }

  function handleSelectSearchResult(result: PlaceSearchResult) {
    setSelectedSearchResult(result);
    setFormTitle(result.name);
    setPlaceAddress(result.address);
    setPlaceLat(result.lat);
    setPlaceLng(result.lng);
    setPlaceCategory(result.category);
  }

  function coverImageFor(res: PlaceSearchResult): string {
    return res.photoName === null ? res.coverImage : placePhotoProxyUrl(res.photoName);
  }

  return (
    <div style={{ paddingBottom: "120px" }}>
      <header className="page-header glass" style={{ display: "flex", justifyContent: "space-between", alignItems: "center", padding: "16px 20px" }}>
        {isEditMode ? (
          <>
            <span style={{ fontSize: "16px", fontWeight: 800 }}>일정 편집</span>
            <button
              onClick={() => { setIsEditMode(false); setEditDragId(null); setEditOverId(null); }}
              style={{ fontSize: "13px", fontWeight: 800, color: "var(--accent)", padding: "6px 16px", background: "var(--accent-subtle)", borderRadius: "10px", border: "none", cursor: "pointer" }}
            >완료</button>
          </>
        ) : (
          <h2 style={{ fontSize: "18px", fontWeight: 800, margin: 0 }}>전체 일정</h2>
        )}
      </header>
      {/* Date selector tabs */}
      {!isEditMode && (
        <div className="date-selector" style={{ marginTop: "8px" }}>
          {dates.map((date) => {
            const dateStr = formatDate(date);
            const isActive = dateStr === selectedDateStr;
            return (
              <button
                key={dateStr}
                onClick={() => setSelectedDateStr(dateStr)}
                className={`date-btn ${isActive ? "active" : ""}`}
              >
                <div className="day">{getDayOfWeek(date)}</div>
                <div className="date">{`${date.getMonth() + 1}/${date.getDate()}`}</div>
              </button>
            );
          })}
        </div>
      )}

      {/* Timeline view */}
      {isEditMode ? (
        /* 편집 모드: 모든 날짜 그룹 */
        <div style={{ padding: "8px 0", animation: "fadeIn 0.15s ease-out" }}>
          {dates.map(date => {
            const dateStr = formatDate(date);
            const dow = getDayOfWeek(date);
            const dayNum = dates.findIndex(d => formatDate(d) === dateStr) + 1;
            const daySchedules = localSchedules
              .filter(s => s.status === "confirmed" && localDateStringFromDateTime(s.startAt ?? "", trip.startDate) === dateStr)
              .sort((a, b) => a.sortOrder - b.sortOrder);
            return (
              <div key={dateStr}>
                <div style={{ padding: "10px 20px 4px", fontSize: "11px", fontWeight: 800, color: "var(--muted)", letterSpacing: "0.05em" }}>
                  {`${date.getMonth()+1}/${date.getDate()} (${dow}) · ${dayNum}일차`}
                </div>
                {daySchedules.length === 0 ? (
                  <div style={{ margin: "0 16px 8px", padding: "10px", borderRadius: "12px", border: "1px dashed var(--border)", textAlign: "center", color: "var(--border)", fontSize: "11px" }}>—</div>
                ) : (
                  daySchedules.map(item => {
                    const isDragging = editDragId === item.id;
                    const isOver = editOverId === item.id && !isDragging;
                    const timeRange = formatTimeRange(item.startAt);
                    return (
                      <div
                        key={item.id}
                        data-edit-sched-id={item.id}
                        onTouchStart={(e) => handleEditCardTouchStart(e, item.id)}
                        onTouchMove={handleEditCardTouchMove}
                        onTouchEnd={handleEditCardTouchEnd}
                        style={{
                          margin: "0 16px 8px",
                          padding: "12px 14px",
                          background: "var(--surface)",
                          border: isOver ? "2px solid var(--accent)" : "1px solid var(--border)",
                          borderRadius: "14px",
                          display: "flex",
                          alignItems: "center",
                          gap: "10px",
                          opacity: isDragging ? 0.25 : 1,
                          animation: isDragging ? "none" : "wiggle 0.4s ease-in-out infinite alternate",
                          cursor: "grab",
                          userSelect: "none",
                          transform: isOver ? "scale(1.02)" : "scale(1)",
                          transition: "transform 0.1s, opacity 0.1s, border-color 0.1s"
                        }}
                      >
                        <i className="fa-solid fa-grip-lines" style={{ color: "var(--muted)", fontSize: "16px", flexShrink: 0 }}></i>
                        <div style={{ flex: 1, minWidth: 0 }}>
                          <div style={{ fontSize: "11px", fontWeight: 700, color: "var(--accent)", marginBottom: "2px", fontFamily: "var(--font-mono)" }}>
                            {timeRange || "시간 미지정"}
                          </div>
                          <div style={{ fontSize: "14px", fontWeight: 800, color: "var(--fg)", overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>
                            {item.title}
                          </div>
                        </div>
                      </div>
                    );
                  })
                )}
              </div>
            );
          })}
        </div>
      ) : (
      <div className="timeline">
        {sortedSchedules.length === 0 ? (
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
              <i className="fa-regular fa-calendar-xmark"></i>
            </div>
            <h3 style={{ fontSize: "15px", fontWeight: 800, color: "var(--fg)", marginBottom: "6px" }}>
              등록된 일정이 없습니다
            </h3>
            <p style={{ fontSize: "12px", color: "var(--muted)", lineHeight: "1.5", margin: 0 }}>
              우측 하단 플러스(+) 버튼을 눌러<br />첫 번째 일정을 추가해보세요!
            </p>
          </div>
        ) : (
          sortedSchedules.map((item, idx) => {
            const timeRange = formatTimeRange(item.startAt);
            const meta = parseDescriptionMeta(item.description);

            const isCreator = currentUserId === item.createdBy;
            const canEditOrDelete = isOwner || isCreator;
            const isDraggingThis = draggedIndex === idx;

            // Sum up expenses for this schedule item
            const scheduleExpenses = expenses.filter((e) => e.scheduleId === item.id && !e.isDeposit);
            const totalAmountBase = scheduleExpenses.reduce((sum, e) => sum + e.amountBase, 0);

            // Group by currency
            const currencyTotals: { [key: string]: number } = {};
            scheduleExpenses.forEach((e) => {
              currencyTotals[e.currency] = (currencyTotals[e.currency] || 0) + e.totalAmount;
            });

            const expenseString = Object.entries(currencyTotals)
              .map(([curr, amt]) => `${amt.toLocaleString()}${curr === "KRW" ? "원" : curr === "JPY" ? "엔" : " " + curr}`)
              .join(" + ");

            const linkedPlace = places.find((p) => p.id === item.placeId);
            const categoryLabel = linkedPlace?.category
              ? (placeCategoryLabels[linkedPlace.category as PlaceCategory] ?? null)
              : null;

            return (
              <div key={item.id} className="timeline-item">
                <div className="time-node" style={{ fontSize: "11px", fontWeight: 800, color: "var(--accent)" }}>{idx + 1}</div>
                <div
                  className="event-card"
                  data-schedule-idx={idx}
                  style={{
                    display: "block",
                    textDecoration: "none",
                    color: "inherit",
                    opacity: (isDraggingThis || touchDragIndex === idx) ? 0.4 : 1,
                    cursor: canEditOrDelete ? "grab" : "pointer",
                    borderLeft: "none",
                    position: "relative",
                    outline: touchOverIndex === idx && touchDragIndex !== idx ? "2px solid var(--accent)" : "none",
                    borderRadius: touchOverIndex === idx && touchDragIndex !== idx ? "16px" : undefined,
                    transition: "opacity 0.15s, outline 0.1s"
                  }}
                  draggable={canEditOrDelete}
                  onDragStart={(e) => handleDragStart(e, idx)}
                  onDragOver={handleDragOver}
                  onDrop={(e) => handleDrop(e, idx)}
                  onDragEnd={handleDragEnd}
                  onTouchStart={(e) => handleTouchStart(e, idx)}
                  onTouchMove={(e) => handleTouchMove(e, idx)}
                  onTouchEnd={handleTouchEnd}
                  onClick={() => {
                    if (touchDragIndex !== null) return;
                    const meta = parseDescriptionMeta(item.description);
                    const isTimeUnspecified = isTimeUnspecifiedDateTime(item.startAt ?? "");
                    const startDate = item.startAt ? new Date(item.startAt) : null;
                    const timeStr = (!isTimeUnspecified && startDate)
                      ? `${String(startDate.getHours()).padStart(2, "0")}:${String(startDate.getMinutes()).padStart(2, "0")}`
                      : "";
                    setSheetSchedule(item);
                    setSheetTitle(item.title);
                    setSheetMemo(meta.memo);
                    setSheetTime(timeStr);
                    setSheetHasTime(!isTimeUnspecified && !!timeStr);
                  }}
                >
                  {/* Row 1: 시간 + 카테고리 */}
                  <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "4px" }}>
                    <span style={{ fontSize: "11px", fontWeight: 700, color: "var(--accent)", fontFamily: "var(--font-mono)" }}>
                      {timeRange ? timeRange : <span style={{ color: "var(--muted)", fontWeight: 400 }}><i className="fa-regular fa-clock" style={{ marginRight: "4px" }}></i>시간 미지정</span>}
                    </span>
                    {categoryLabel && (
                      <span style={{ fontSize: "10px", fontWeight: 700, color: "var(--muted)", background: "var(--bg)", padding: "2px 7px", borderRadius: "6px", border: "1px solid var(--border)" }}>
                        {categoryLabel}
                      </span>
                    )}
                  </div>

                  {/* Row 2: 제목 */}
                  <div style={{ fontSize: "14px", fontWeight: 800, color: "var(--fg)", lineHeight: "1.3", marginBottom: "3px" }}>
                    {item.title}
                  </div>

                  {/* Row 4: 메모 (고정 높이) */}
                  <div style={{ fontSize: "11px", color: "var(--muted)", height: "16px", overflow: "hidden", marginBottom: "6px", lineHeight: "16px" }}>
                    {meta.memo}
                  </div>

                  {/* Row 5: 링크 뱃지 (고정 높이) */}
                  <div style={{ height: "20px", display: "flex", gap: "6px", alignItems: "center", marginBottom: "6px" }}>
                    {meta.links.map((link, lidx) => (
                      <span key={lidx} style={{ fontSize: "10px", padding: "2px 7px", background: "var(--accent-subtle)", color: "var(--accent)", borderRadius: "6px", fontWeight: 700 }}>
                        <i className={link.type === "youtube" ? "fa-brands fa-youtube" : "fa-solid fa-blog"} style={{ marginRight: "4px" }}></i>
                        {link.type === "youtube" ? "유튜브" : "블로그"}
                      </span>
                    ))}
                  </div>

                  {/* Row 6: 경비 + 날짜이동 + 삭제 */}
                  <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
                    <span style={{ fontSize: "12px", fontWeight: 700, color: scheduleExpenses.length > 0 ? "var(--fg)" : "var(--muted)" }}>
                      {scheduleExpenses.length > 0 ? expenseString : `0${trip.baseCurrency === "JPY" ? "엔" : trip.baseCurrency === "USD" ? "$" : "원"}`}
                    </span>
                    {canEditOrDelete && (
                      <div style={{ display: "flex", alignItems: "center", gap: "4px", position: "relative" }}>
                        {/* 날짜 이동 버튼 */}
                        <button
                          type="button"
                          onClick={(e) => { e.preventDefault(); e.stopPropagation(); setMoveDateMenuIdx(moveDateMenuIdx === idx ? null : idx); }}
                          style={{ color: "var(--accent)", opacity: 0.8, padding: "4px 6px", fontSize: "13px" }}
                          title="다른 날짜로 이동"
                        >
                          <i className="fa-regular fa-calendar-days"></i>
                        </button>

                        {/* 날짜 드롭다운 */}
                        {moveDateMenuIdx === idx && (
                          <div
                            style={{
                              position: "absolute",
                              bottom: "28px",
                              right: "0",
                              background: "var(--surface)",
                              border: "1px solid var(--border)",
                              borderRadius: "12px",
                              boxShadow: "var(--shadow-md)",
                              zIndex: 50,
                              padding: "6px",
                              display: "flex",
                              flexDirection: "column",
                              gap: "2px",
                              minWidth: "120px"
                            }}
                            onClick={(e) => e.stopPropagation()}
                          >
                            {dates
                              .filter((d) => formatDate(d) !== selectedDateStr)
                              .map((d) => {
                                const dateStr = formatDate(d);
                                const month = d.getMonth() + 1;
                                const day = d.getDate();
                                const dow = ["일","월","화","수","목","금","토"][d.getDay()] ?? "";
                                return (
                                  <button
                                    key={dateStr}
                                    type="button"
                                    onClick={(e) => { e.preventDefault(); e.stopPropagation(); handleMoveToDate(idx, dateStr); }}
                                    style={{
                                      padding: "8px 12px",
                                      borderRadius: "8px",
                                      fontSize: "12px",
                                      fontWeight: 700,
                                      color: "var(--fg)",
                                      background: "transparent",
                                      border: "none",
                                      cursor: "pointer",
                                      textAlign: "left",
                                      whiteSpace: "nowrap"
                                    }}
                                    onMouseEnter={(e) => { (e.currentTarget as HTMLButtonElement).style.background = "var(--accent-subtle)"; }}
                                    onMouseLeave={(e) => { (e.currentTarget as HTMLButtonElement).style.background = "transparent"; }}
                                  >
                                    {month}/{day} ({dow})
                                  </button>
                                );
                              })}
                          </div>
                        )}

                        {/* 삭제 버튼 */}
                        <form
                          action={deleteScheduleAction}
                          id={`delete-schedule-form-${item.id}`}
                          onSubmit={(e) => { e.preventDefault(); e.stopPropagation(); }}
                          onClick={(e) => { e.preventDefault(); e.stopPropagation(); }}
                        >
                          <input name="tripId" type="hidden" value={trip.id} />
                          <input name="id" type="hidden" value={item.id} />
                          <button
                            type="button"
                            onClick={(e) => {
                              e.preventDefault();
                              e.stopPropagation();
                              setDialog({
                                isOpen: true,
                                type: "confirm",
                                title: "일정 삭제",
                                message: `"${item.title}" 일정을 삭제하시겠습니까?`,
                                onConfirm: () => {
                                  setDialog((prev) => ({ ...prev, isOpen: false }));
                                  const targetForm = document.getElementById(`delete-schedule-form-${item.id}`) as HTMLFormElement;
                                  if (targetForm) targetForm.submit();
                                },
                                onCancel: () => setDialog((prev) => ({ ...prev, isOpen: false }))
                              });
                            }}
                            style={{ color: "var(--danger)", opacity: 0.7, padding: "4px 6px", fontSize: "13px" }}
                            title="일정 삭제"
                          >
                            <i className="fa-regular fa-trash-can"></i>
                          </button>
                        </form>
                      </div>
                    )}
                  </div>
                </div>
              </div>
            );
          })
        )}
      </div>
      )}

      {/* Floating Add Button */}
      {!isEditMode && (
        <button
          onClick={() => setIsModalOpen(true)}
          className="btn-fab"
          style={{ bottom: "100px", right: "24px" }}
          aria-label="일정 추가"
        >
          <i className="fa-solid fa-plus"></i>
        </button>
      )}

      {/* RENEWED BEAUTIFUL ADD SCHEDULE MODAL */}
      {isModalOpen && (
        <div style={{
          position: "fixed",
          inset: 0,
          backgroundColor: "rgba(0, 0, 0, 0.4)",
          backdropFilter: "blur(6px)",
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
              borderTopLeftRadius: "28px",
              borderTopRightRadius: "28px",
              padding: "24px",
              boxShadow: "0 -10px 40px rgba(0,0,0,0.15)",
              maxHeight: "85vh",
              overflowY: "auto",
              paddingBottom: "40px"
            }}
            onClick={(e) => e.stopPropagation()}
          >
            <div className="flex justify-between items-center mb-6" style={{ borderBottom: "1px solid var(--border)", paddingBottom: "12px" }}>
              <div style={{ display: "flex", alignItems: "center", gap: "8px" }}>
                <i className="fa-solid fa-calendar-plus" style={{ color: "var(--accent)", fontSize: "20px" }}></i>
                <h2 style={{ fontSize: "18px", fontWeight: 900 }}>일정 등록 ({selectedDateStr})</h2>
              </div>
              <button onClick={() => setIsModalOpen(false)} style={{ fontSize: "20px", color: "var(--muted)" }}>
                <i className="fa-solid fa-xmark"></i>
              </button>
            </div>

            <form
              className="stacked-form"
              action={createScheduleAction}
              onSubmit={() => setIsModalOpen(false)}
            >
              <input name="tripId" type="hidden" value={trip.id} />
              
              {/* Auto designated form parameters based on selectedDateStr and simplified input fields */}
              <input
                type="hidden"
                name="startAt"
                value={buildLocalDateTimeWithOffset({ date: selectedDateStr, time: derivedStartTime })}
              />

              {/* hidden inputs for place registration */}
              <input type="hidden" name="placeAddress" value={placeAddress} />
              <input type="hidden" name="placeLat" value={placeLat} />
              <input type="hidden" name="placeLng" value={placeLng} />
              <input type="hidden" name="placeCategory" value={placeCategory} />
              <input type="hidden" name="placeMemo" value={selectedSearchResult ? `[coverImage: ${coverImageFor(selectedSearchResult)}]` : ""} />
              <input name="sortOrder" type="hidden" value={nextScheduleSortOrder} />

              {/* 1. Place Name Input (Editable, Moved to Top) */}
              <div className="input-group" style={{ marginBottom: "16px" }}>
                <label style={{ fontSize: "12px", fontWeight: 700 }}>장소 이름 (필수)</label>
                <input 
                  name="title" 
                  type="text" 
                  placeholder="장소를 직접 입력하거나 아래 구글맵으로 검색하여 선택하세요." 
                  value={formTitle}
                  onChange={(e) => setFormTitle(e.target.value)}
                  style={{ padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%", backgroundColor: "var(--surface)", fontSize: "13px" }}
                  required 
                />
              </div>

              {/* 2. Google Maps Search Area (Moved below Place Name) */}
              <div className="input-group" style={{ marginBottom: "16px", padding: "12px", backgroundColor: "var(--bg)", borderRadius: "14px", border: "1px solid var(--border)" }}>
                <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", marginBottom: "6px", display: "block" }}>구글맵 장소 연동 (선택사항)</label>
                <div style={{ display: "flex", gap: "8px", marginBottom: "8px", alignItems: "stretch" }}>
                  <input
                    type="text"
                    placeholder="예: 야끼니꾸, 신사, 온천 등 검색..."
                    value={placeSearch.query}
                    onChange={(e) => placeSearch.setQuery(e.target.value)}
                    style={{ flex: 1, padding: "10px", borderRadius: "10px", border: "1px solid var(--border)", backgroundColor: "var(--surface)", fontSize: "13px", height: "40px", boxSizing: "border-box", margin: 0 }}
                    onKeyDown={(e) => {
                      if (e.key === "Enter") {
                        e.preventDefault();
                        handleSearchPlace(e);
                      }
                    }}
                  />
                  <button
                    type="button"
                    onClick={handleSearchPlace}
                    className="btn-primary"
                    style={{ padding: "0 16px", borderRadius: "10px", height: "40px", fontSize: "13px", boxSizing: "border-box", border: "1px solid transparent", margin: 0, display: "inline-flex", alignItems: "center", justifyContent: "center" }}
                    disabled={placeSearch.isSearching}
                  >
                    {placeSearch.isSearching ? (
                      <i className="fa-solid fa-spinner fa-spin"></i>
                    ) : (
                      "검색"
                    )}
                  </button>
                </div>

                {placeSearch.errorMessage === null ? null : (
                  <div style={{ fontSize: "10px", color: "var(--danger)", padding: "4px 2px" }}>{placeSearch.errorMessage}</div>
                )}

                {/* 검색 결과 후보 리스트 */}
                {!selectedSearchResult && placeSearch.hasSearched && (
                  <div style={{
                    marginTop: "10px",
                    border: "1px solid var(--border)",
                    borderRadius: "12px",
                    maxHeight: "160px",
                    overflowY: "auto",
                    backgroundColor: "var(--surface)",
                    padding: "6px"
                  }}>
                    <div style={{ fontSize: "10px", color: "var(--muted)", padding: "4px 8px" }}>검색 결과 후보 ({placeSearch.results.length})</div>
                    {placeSearch.results.map((res, index) => (
                      <div
                        key={`${res.name}-${res.lat}-${res.lng}`}
                        onClick={() => handleSelectSearchResult(res)}
                        style={{
                          padding: "8px",
                          borderRadius: "8px",
                          cursor: "pointer",
                          display: "flex",
                          gap: "8px",
                          alignItems: "center",
                          borderBottom: index < placeSearch.results.length - 1 ? "1px solid var(--border)" : "none"
                        }}
                        className="search-item-hover"
                      >
                        <img src={coverImageFor(res)} alt={res.name} style={{ width: "32px", height: "32px", objectFit: "cover", borderRadius: "6px" }} />
                        <div style={{ overflow: "hidden" }}>
                          <div style={{ fontSize: "12px", fontWeight: 700, color: "var(--fg)", whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{res.name}</div>
                          <div style={{ fontSize: "10px", color: "var(--muted)", whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{res.address}</div>
                        </div>
                      </div>
                    ))}
                  </div>
                )}

                {/* 선택된 장소 표시 및 재검색 버튼 */}
                {selectedSearchResult && (
                  <div style={{
                    marginTop: "8px",
                    padding: "10px",
                    borderRadius: "10px",
                    backgroundColor: "var(--surface)",
                    border: "1px solid var(--accent)",
                    display: "flex",
                    justifyContent: "space-between",
                    alignItems: "center"
                  }}>
                    <div style={{ display: "flex", gap: "10px", alignItems: "center", overflow: "hidden" }}>
                      <img src={coverImageFor(selectedSearchResult)} alt={selectedSearchResult.name} style={{ width: "36px", height: "36px", objectFit: "cover", borderRadius: "6px" }} />
                      <div style={{ overflow: "hidden" }}>
                        <div style={{ fontSize: "11px", fontWeight: 800, color: "var(--fg)", whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{selectedSearchResult.name}</div>
                        <div style={{ fontSize: "9px", color: "var(--muted)", whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>{selectedSearchResult.address}</div>
                      </div>
                    </div>
                    <button
                      type="button"
                      onClick={() => {
                        setSelectedSearchResult(null);
                        setFormTitle("");
                        setPlaceAddress("");
                        setPlaceLat("");
                        setPlaceLng("");
                      }}
                      style={{
                        fontSize: "10px",
                        color: "var(--accent)",
                        background: "var(--accent-subtle)",
                        border: "none",
                        padding: "4px 8px",
                        borderRadius: "6px",
                        cursor: "pointer",
                        fontWeight: "bold",
                        flexShrink: 0
                      }}
                    >
                      해제
                    </button>
                  </div>
                )}
              </div>

              {/* 3. Category Select */}
              <div className="input-group" style={{ marginBottom: "16px" }}>
                <label style={{ fontSize: "12px", fontWeight: 700 }}>분류 카테고리</label>
                <CustomSelect
                  value={placeCategory}
                  onChange={setPlaceCategory}
                  options={[
                    { value: "etc", label: "기타 (자유 일정)" },
                    { value: "airport", label: "공항" },
                    { value: "accommodation", label: "숙소" },
                    { value: "restaurant", label: "음식점" },
                    { value: "cafe", label: "카페" },
                    { value: "landmark", label: "관광지" },
                    { value: "shopping", label: "쇼핑" },
                    { value: "transport", label: "교통" }
                  ]}
                />
              </div>

              {/* 4. Time Picker (Custom Select Dropdowns) */}
              <div className="card" style={{ padding: "16px", marginBottom: "16px", backgroundColor: "var(--surface)" }}>
                <div style={{ fontSize: "12px", fontWeight: 700, color: "var(--fg)", marginBottom: "12px" }}>시간 설정 (선택 사항)</div>
                
                <div style={{ display: "flex", gap: "6px" }}>
                  <div style={{ flex: 1 }}>
                    <CustomSelect
                      value={ampm}
                      onChange={setAmpm}
                      placeholder="오전/오후"
                      options={[
                        { value: "AM", label: "오전" },
                        { value: "PM", label: "오후" }
                      ]}
                    />
                  </div>
                  
                  <div style={{ flex: 1 }}>
                    <CustomSelect
                      value={hourSelect}
                      onChange={setHourSelect}
                      placeholder="시"
                      options={Array.from({ length: 12 }, (_, i) => i + 1).map((h) => ({
                        value: String(h),
                        label: `${h}시`
                      }))}
                    />
                  </div>

                  <div style={{ flex: 1 }}>
                    <CustomSelect
                      value={minuteSelect}
                      onChange={setMinuteSelect}
                      placeholder="분"
                      options={Array.from({ length: 12 }, (_, i) => i * 5).map((m) => {
                        const mStr = String(m).padStart(2, "0");
                        return {
                          value: mStr,
                          label: `${mStr}분`
                        };
                      })}
                    />
                  </div>
                </div>

                <p style={{ fontSize: "10px", color: "var(--muted)", marginTop: "10px", lineHeight: "1.3" }}>
                  * 세 개의 항목을 모두 선택하면 시간이 설정됩니다. 비워두시면 시간 미지정으로 저장됩니다.
                </p>
              </div>

              {/* 5. Description */}
              <div className="input-group" style={{ marginBottom: "20px" }}>
                <label style={{ fontSize: "12px", fontWeight: 700 }}>상세 메모</label>
                <textarea 
                  name="description" 
                  placeholder="일정에 대한 추가 메모나 정보를 적어보세요..." 
                  style={{ minHeight: "80px", padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%" }} 
                />
              </div>

              <button className="btn-primary" type="submit" style={{ width: "100%", height: "50px", borderRadius: "12px", fontSize: "15px", fontWeight: 800 }}>
                <i className="fa-solid fa-check"></i> 등록 완료
              </button>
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

      {/* 일정 빠른 편집 바텀 시트 */}
      {sheetSchedule && (
        <div
          style={{ position: "fixed", inset: 0, background: "rgba(0,0,0,0.5)", zIndex: 200, display: "flex", alignItems: "flex-end" }}
          onClick={() => setSheetSchedule(null)}
        >
          <div
            style={{ width: "100%", background: "var(--surface)", borderRadius: "24px 24px 0 0", padding: "20px 20px 0", maxHeight: "85vh", overflowY: "auto" }}
            onClick={e => e.stopPropagation()}
          >
            {/* 핸들 */}
            <div style={{ width: "40px", height: "4px", background: "var(--border)", borderRadius: "2px", margin: "0 auto 16px" }} />

            {/* 헤더 */}
            <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "16px" }}>
              <h3 style={{ fontSize: "16px", fontWeight: 800, margin: 0 }}>일정 편집</h3>
              <Link
                href={`/trips/${trip.id}/schedule/${sheetSchedule.id}`}
                style={{ fontSize: "12px", fontWeight: 700, color: "var(--accent)" }}
                onClick={() => setSheetSchedule(null)}
              >
                전체 보기 →
              </Link>
            </div>

            <form
              action={async (fd: FormData) => {
                setSheetSaving(true);
                if (sheetHasTime && sheetTime) {
                  const dateStr = localDateStringFromDateTime(sheetSchedule.startAt ?? trip.startDate, trip.startDate);
                  const newStartAt = buildLocalDateTimeWithOffset({ date: dateStr, time: sheetTime });
                  fd.append("startAt", newStartAt);
                  fd.append("endAt", newStartAt);
                } else if (!sheetHasTime && sheetSchedule.startAt) {
                  const dateStr = localDateStringFromDateTime(sheetSchedule.startAt, trip.startDate);
                  const newStartAt = buildLocalDateTimeWithOffset({ date: dateStr, time: "00:00" });
                  fd.append("startAt", newStartAt);
                  fd.append("endAt", newStartAt);
                }
                await quickUpdateScheduleAction(fd);
                setSheetSchedule(null);
                setSheetSaving(false);
                router.refresh();
              }}
            >
              <input type="hidden" name="id" value={sheetSchedule.id} />
              <input type="hidden" name="tripId" value={trip.id} />

              <div style={{ marginBottom: "12px" }}>
                <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>제목</label>
                <input
                  name="title"
                  value={sheetTitle}
                  onChange={e => setSheetTitle(e.target.value)}
                  style={{ width: "100%", padding: "10px 12px", borderRadius: "10px", border: "1px solid var(--border)", fontSize: "14px", fontWeight: 700, background: "var(--bg)", color: "var(--fg)", boxSizing: "border-box" }}
                />
              </div>

              <div style={{ marginBottom: "12px" }}>
                <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>시간</label>
                <div style={{ display: "flex", gap: "8px", alignItems: "center" }}>
                  <label style={{ display: "flex", alignItems: "center", gap: "6px", fontSize: "13px", cursor: "pointer" }}>
                    <input
                      type="checkbox"
                      checked={sheetHasTime}
                      onChange={e => setSheetHasTime(e.target.checked)}
                    />
                    시간 지정
                  </label>
                  {sheetHasTime && (
                    <input
                      type="time"
                      value={sheetTime}
                      onChange={e => setSheetTime(e.target.value)}
                      style={{ flex: 1, padding: "8px 12px", borderRadius: "10px", border: "1px solid var(--border)", fontSize: "13px", background: "var(--bg)", color: "var(--fg)" }}
                    />
                  )}
                </div>
              </div>

              <div style={{ marginBottom: "16px" }}>
                <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>메모</label>
                <textarea
                  name="memo"
                  value={sheetMemo}
                  onChange={e => setSheetMemo(e.target.value)}
                  rows={2}
                  style={{ width: "100%", padding: "10px 12px", borderRadius: "10px", border: "1px solid var(--border)", fontSize: "13px", background: "var(--bg)", color: "var(--fg)", resize: "none", boxSizing: "border-box" }}
                />
              </div>

              <div style={{ display: "flex", gap: "8px", paddingBottom: "env(safe-area-inset-bottom, 24px)", marginBottom: "16px" }}>
                <button
                  type="button"
                  onClick={() => setSheetSchedule(null)}
                  className="btn-secondary"
                  style={{ flex: 1, padding: "12px" }}
                >
                  취소
                </button>
                <button
                  type="submit"
                  disabled={sheetSaving}
                  className="btn-primary"
                  style={{ flex: 2, padding: "12px" }}
                >
                  {sheetSaving ? "저장 중..." : "저장"}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      <TripNav tripId={trip.id} />
    </div>
  );
}
