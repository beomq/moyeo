"use client";

import { useState, useEffect } from "react";
import Link from "next/link";
import { createScheduleAction } from "@/app/actions";
import { deleteScheduleAction } from "@/app/deleteActions";
import type { Trip, Place, ScheduleItem, Expense, TripMember } from "@/lib/types";
import { buildLocalDateTimeWithOffset, isTimeUnspecifiedDateTime, localDateStringFromDateTime } from "@/lib/scheduleDateTime";
import { TripNav } from "@/components/TripNav";
import { CustomDialog } from "@/components/CustomDialog";
import { AddPlaceModal } from "../places/AddPlaceModal";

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
  const dates = getDatesInRange(trip.startDate, trip.endDate);
  const [selectedDateStr, setSelectedDateStr] = useState<string>(
    dates[0] ? formatDate(dates[0]) : trip.startDate
  );
  
  // Modals status
  const [isModalOpen, setIsModalOpen] = useState(false);
  const [isPlaceModalOpen, setIsPlaceModalOpen] = useState(false);

  // Local state for interactive order swap
  const [localSchedules, setLocalSchedules] = useState<ScheduleItem[]>([]);

  // Form States for creating schedule (Simplified UX)
  const [formTitle, setFormTitle] = useState("");
  const [inputStartTime, setInputStartTime] = useState("");
  const [selectedPlaceId, setSelectedPlaceId] = useState("");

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

  // Clean form values on modal open
  useEffect(() => {
    if (isModalOpen) {
      setFormTitle("");
      setInputStartTime("");
      setSelectedPlaceId("");
    }
  }, [isModalOpen]);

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

  // Filter schedules matching the selected date
  const filteredSchedules = localSchedules.filter((item) => {
    const itemDate = item.startAt ? localDateStringFromDateTime(item.startAt, selectedDateStr) : "";
    return itemDate === selectedDateStr;
  });
  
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
  function handleSwapOrder(index: number, direction: "up" | "down") {
    const targetIdx = direction === "up" ? index - 1 : index + 1;
    if (targetIdx < 0 || targetIdx >= sortedSchedules.length) return;

    const currentItem = sortedSchedules[index];
    const targetItem = sortedSchedules[targetIdx];
    if (!currentItem || !targetItem) return;

    // Swapping local orders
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
    showAlertDialog(
      "순서 변경 완료", 
      `순서가 정상적으로 변경되었습니다.`
    );
  }



  // Handlers for place selection change
  function handlePlaceSelectChange(placeId: string) {
    setSelectedPlaceId(placeId);
    const selectedPlace = places.find((p) => p.id === placeId);
    if (selectedPlace) {
      setFormTitle(selectedPlace.name);
    }
  }

  return (
    <div style={{ paddingBottom: "120px" }}>
      <header className="page-header glass" style={{ display: "flex", justifyContent: "space-between", alignItems: "center", padding: "16px 20px" }}>
        <h2 style={{ fontSize: "18px", fontWeight: 800, margin: 0 }}>전체 일정</h2>
      </header>
      {/* Date selector tabs */}
      <div className="date-selector">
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

      {/* Timeline view */}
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
            const associatedPlace = places.find((p) => p.id === item.placeId);
            const timeRange = formatTimeRange(item.startAt);
            const meta = parseDescriptionMeta(item.description);

            return (
              <div key={item.id} className="timeline-item">
                <div className="time-node"></div>
                <Link
                  href={`/trips/${trip.id}/schedule/${item.id}`}
                  className="event-card"
                  style={{ display: "block", textDecoration: "none", color: "inherit" }}
                >
                  <div className="flex justify-between items-start">
                    {timeRange ? (
                      <div className="event-time">{timeRange}</div>
                    ) : (
                      <div className="event-time" style={{ color: "var(--muted)", fontWeight: "normal" }}>
                        <i className="fa-regular fa-clock" style={{ marginRight: "4px" }}></i>시간 미지정
                      </div>
                    )}
                    
                    {/* Swappers and Trash elements */}
                    <div style={{ display: "flex", alignItems: "center", gap: "8px" }} onClick={(e) => e.stopPropagation()}>
                      <button onClick={() => handleSwapOrder(idx, "up")} disabled={idx === 0} style={{ opacity: idx === 0 ? 0.3 : 0.8, padding: "4px" }} title="순서 위로">
                        <i className="fa-solid fa-angle-up" style={{ fontSize: "15px" }}></i>
                      </button>
                      <button onClick={() => handleSwapOrder(idx, "down")} disabled={idx === sortedSchedules.length - 1} style={{ opacity: idx === sortedSchedules.length - 1 ? 0.3 : 0.8, padding: "4px" }} title="순서 아래로">
                        <i className="fa-solid fa-angle-down" style={{ fontSize: "15px" }}></i>
                      </button>

                      <form 
                        action={deleteScheduleAction} 
                        id={`delete-schedule-form-${item.id}`}
                        onSubmit={(e) => e.preventDefault()}
                      >
                        <input name="tripId" type="hidden" value={trip.id} />
                        <input name="id" type="hidden" value={item.id} />
                        <button 
                          type="button" 
                          onClick={() => {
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
                          style={{ color: "var(--danger)", opacity: 0.7, padding: "4px" }} 
                          title="일정 삭제"
                        >
                          <i className="fa-regular fa-trash-can"></i>
                        </button>
                      </form>
                    </div>
                  </div>
                  
                  <div className="event-title">{item.title}</div>
                  {meta.memo && <div className="event-desc">{meta.memo}</div>}
                  
                  {/* Links previews count */}
                  {meta.links.length > 0 && (
                    <div style={{ margin: "6px 0", display: "flex", gap: "6px", flexWrap: "wrap" }}>
                      {meta.links.map((link, lidx) => (
                        <span key={lidx} className="badge" style={{ fontSize: "10px", padding: "2px 6px", background: "var(--accent-subtle)", color: "var(--accent)" }}>
                          <i className={link.type === "youtube" ? "fa-brands fa-youtube" : "fa-solid fa-blog"} style={{ marginRight: "4px" }}></i>
                          {link.type === "youtube" ? "유튜브" : "블로그"}
                        </span>
                      ))}
                    </div>
                  )}

                  <div className="event-actions" style={{ marginTop: "12px" }}>
                    {associatedPlace && (
                      <span className="action-tag" style={{ background: "var(--accent-subtle)", color: "var(--accent)", fontWeight: 700 }}>
                        <i className="fa-solid fa-location-dot"></i> {associatedPlace.name}
                      </span>
                    )}

                  </div>
                </Link>
              </div>
            );
          })
        )}
      </div>

      {/* Floating Add Button */}
      <button
        onClick={() => setIsModalOpen(true)}
        className="btn-fab"
        style={{ bottom: "100px", right: "24px" }}
        aria-label="일정 추가"
      >
        <i className="fa-solid fa-plus"></i>
      </button>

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
                value={buildLocalDateTimeWithOffset({ date: selectedDateStr, time: inputStartTime })}
              />

              {/* 1. Place select box first (triggers auto title) */}
              <div className="input-group">
                <label>연결할 여행 장소</label>
                <select 
                  name="placeId" 
                  value={selectedPlaceId}
                  onChange={(e) => handlePlaceSelectChange(e.target.value)}
                  style={{ padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%", height: "46px", backgroundColor: "var(--surface)" }}
                >
                  <option value="">장소 지정 안 함 (자유 일정)</option>
                  {places.map((place) => (
                    <option key={place.id} value={place.id}>
                      {place.name}
                    </option>
                  ))}
                </select>
                <div style={{ marginTop: "6px", textAlign: "right" }}>
                  <button
                    type="button"
                    onClick={() => setIsPlaceModalOpen(true)}
                    style={{
                      fontSize: "11px",
                      color: "var(--accent)",
                      background: "var(--accent-subtle)",
                      border: "none",
                      padding: "6px 12px",
                      borderRadius: "8px",
                      fontWeight: 700,
                      cursor: "pointer"
                    }}
                  >
                    <i className="fa-solid fa-map-location-dot" style={{ marginRight: "4px" }}></i> 구글맵에서 새 장소 검색해 추가
                  </button>
                </div>
              </div>

              {/* 2. Title field (auto-populated by place change, editable) */}
              <div className="input-group">
                <label>일정 이름 (직접 수정 가능)</label>
                <input 
                  name="title" 
                  type="text" 
                  placeholder="장소를 선택하면 이름이 자동 지정됩니다." 
                  value={formTitle}
                  onChange={(e) => setFormTitle(e.target.value)}
                  style={{ padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%", backgroundColor: "var(--surface)" }}
                  required 
                />
              </div>

              {/* 3. Time selector (Simple optional inputs, no checkboxes) */}
              <div className="card" style={{ padding: "16px", marginBottom: "16px", backgroundColor: "var(--surface)" }}>
                <div style={{ fontSize: "12px", fontWeight: 700, color: "var(--fg)", marginBottom: "8px" }}>시간 설정 (선택 사항)</div>
                <div>
                  <label style={{ fontSize: "11px", color: "var(--muted)", marginBottom: "4px", display: "block" }}>시작 시각</label>
                  <input 
                    type="time" 
                    value={inputStartTime} 
                    onChange={(e) => setInputStartTime(e.target.value)} 
                    style={{ padding: "8px", borderRadius: "8px", border: "1px solid var(--border)", width: "100%", backgroundColor: "var(--bg)", color: "var(--fg)" }}
                  />
                </div>
                <p style={{ fontSize: "10px", color: "var(--muted)", marginTop: "8px", lineHeight: "1.3" }}>
                  * 시간을 입력하지 않으면 시간 미지정 일정으로 등록됩니다.
                </p>
              </div>

              {/* Hiding sortOrder, auto assigned to the end of schedules */}
              <input name="sortOrder" type="hidden" value={localSchedules.length + 1} />

              <div className="input-group">
                <label>상세 메모</label>
                <textarea 
                  name="description" 
                  placeholder="일정에 대한 추가 메모나 정보를 적어보세요..." 
                  style={{ minHeight: "80px", padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%" }} 
                />
              </div>

              <button className="btn-primary" type="submit" style={{ width: "100%", height: "50px", borderRadius: "12px", fontSize: "15px", fontWeight: 800 }}>
                <i className="fa-solid fa-check"></i> 일정 등록 완료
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

      {isPlaceModalOpen && (
        <AddPlaceModal 
          trip={trip} 
          onClose={() => setIsPlaceModalOpen(false)} 
          redirectTo={`/trips/${trip.id}/schedule`} 
        />
      )}

      <TripNav tripId={trip.id} />
    </div>
  );
}
