"use client";

import { useState, useEffect } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { createScheduleAction } from "@/app/actions";
import { deleteScheduleAction } from "@/app/deleteActions";
import type { Trip, Place, ScheduleItem, Expense, TripMember } from "@/lib/types";
import { buildLocalDateTimeWithOffset, isTimeUnspecifiedDateTime, localDateStringFromDateTime } from "@/lib/scheduleDateTime";
import { TripNav } from "@/components/TripNav";
import { CustomSelect } from "@/components/CustomSelect";
import { CustomDialog } from "@/components/CustomDialog";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";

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
  const [localSchedules, setLocalSchedules] = useState<ScheduleItem[]>([]);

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

  // Drag and Drop States
  const [currentUserId, setCurrentUserId] = useState<string | null>(null);
  const [draggedIndex, setDraggedIndex] = useState<number | null>(null);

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
  const [searchQuery, setSearchQuery] = useState("");
  const [searchResults, setSearchResults] = useState<SearchResult[]>([]);
  const [hasSearched, setHasSearched] = useState(false);
  const [selectedSearchResult, setSelectedSearchResult] = useState<SearchResult | null>(null);
  const [searchingPlace, setSearchingPlace] = useState(false);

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

  // Clean form values on modal open
  useEffect(() => {
    if (isModalOpen) {
      setFormTitle("");
      setAmpm("");
      setHourSelect("");
      setMinuteSelect("");
      setSearchQuery("");
      setSearchResults([]);
      setHasSearched(false);
      setSelectedSearchResult(null);
      setPlaceAddress("");
      setPlaceLat("");
      setPlaceLng("");
      setPlaceCategory("etc");
      setSearchingPlace(false);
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
    const targetItem = sortedSchedules[targetIndex];
    if (!currentItem || !targetItem) return;

    const isCreator = currentUserId === currentItem.createdBy;
    const canEditOrDelete = isOwner || isCreator;
    if (!canEditOrDelete) {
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
    setDraggedIndex(null);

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
  };

  const handleDragEnd = () => {
    setDraggedIndex(null);
  };

  async function handleSearchPlace(e: React.FormEvent) {
    e.preventDefault();
    if (!searchQuery.trim()) return;

    setSearchingPlace(true);
    setHasSearched(true);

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
      setSearchingPlace(false);
    }
  }

  function handleSelectSearchResult(result: SearchResult) {
    setSelectedSearchResult(result);
    setFormTitle(result.name);
    setPlaceAddress(result.address);
    setPlaceLat(result.lat);
    setPlaceLng(result.lng);
    setPlaceCategory(result.category);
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

            return (
              <div key={item.id} className="timeline-item">
                <div className="time-node" style={{ fontSize: "11px", fontWeight: 800, color: "var(--accent)" }}>{idx + 1}</div>
                <Link
                  href={`/trips/${trip.id}/schedule/${item.id}`}
                  className="event-card"
                  style={{ 
                    display: "block", 
                    textDecoration: "none", 
                    color: "inherit",
                    opacity: isDraggingThis ? 0.4 : 1,
                    cursor: canEditOrDelete ? "grab" : "pointer",
                    borderLeft: "none",
                    position: "relative"
                  }}
                  draggable={canEditOrDelete}
                  onDragStart={(e) => handleDragStart(e, idx)}
                  onDragOver={handleDragOver}
                  onDrop={(e) => handleDrop(e, idx)}
                  onDragEnd={handleDragEnd}
                >
                  <div className="flex justify-between items-start">
                    {timeRange ? (
                      <div className="event-time">{timeRange}</div>
                    ) : (
                      <div className="event-time" style={{ color: "var(--muted)", fontWeight: "normal" }}>
                        <i className="fa-regular fa-clock" style={{ marginRight: "4px" }}></i>시간 미지정
                      </div>
                    )}
                    
                    {/* Trash element (Removing swappers and grip icons) */}
                    {canEditOrDelete && (
                      <div 
                        style={{ display: "flex", alignItems: "center", gap: "8px" }} 
                        onClick={(e) => { e.stopPropagation(); e.preventDefault(); }}
                      >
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
                            style={{ color: "var(--danger)", opacity: 0.7, padding: "4px" }} 
                            title="일정 삭제"
                          >
                            <i className="fa-regular fa-trash-can"></i>
                          </button>
                        </form>
                      </div>
                    )}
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
                    {scheduleExpenses.length > 0 ? (
                      <span className="action-tag" style={{ background: "var(--accent-subtle)", color: "var(--accent)", fontWeight: 700 }}>
                        <i className="fa-solid fa-wallet" style={{ marginRight: "4px" }}></i>
                        {expenseString}
                        {Object.keys(currencyTotals).length > 1 || !currencyTotals[trip.baseCurrency] ? ` (환산: ${totalAmountBase.toLocaleString()}원)` : ""}
                      </span>
                    ) : (
                      <span className="action-tag" style={{ background: "var(--bg)", color: "var(--muted)", fontWeight: "normal" }}>
                        <i className="fa-solid fa-wallet" style={{ marginRight: "4px" }}></i>지출 없음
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
                value={buildLocalDateTimeWithOffset({ date: selectedDateStr, time: derivedStartTime })}
              />

              {/* hidden inputs for place registration */}
              <input type="hidden" name="placeAddress" value={placeAddress} />
              <input type="hidden" name="placeLat" value={placeLat} />
              <input type="hidden" name="placeLng" value={placeLng} />
              <input type="hidden" name="placeCategory" value={placeCategory} />
              <input name="sortOrder" type="hidden" value={localSchedules.length + 1} />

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
                <div style={{ display: "flex", gap: "8px", marginBottom: "8px" }}>
                  <input
                    type="text"
                    placeholder="예: 야끼니꾸, 신사, 온천 등 검색..."
                    value={searchQuery}
                    onChange={(e) => setSearchQuery(e.target.value)}
                    style={{ flex: 1, padding: "10px", borderRadius: "10px", border: "1px solid var(--border)", backgroundColor: "var(--surface)", fontSize: "13px" }}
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
                    style={{ padding: "0 16px", borderRadius: "10px", height: "40px", fontSize: "13px" }}
                    disabled={searchingPlace}
                  >
                    {searchingPlace ? (
                      <i className="fa-solid fa-spinner fa-spin"></i>
                    ) : (
                      "검색"
                    )}
                  </button>
                </div>

                {/* 검색 결과 후보 리스트 */}
                {!selectedSearchResult && hasSearched && (
                  <div style={{
                    marginTop: "10px",
                    border: "1px solid var(--border)",
                    borderRadius: "12px",
                    maxHeight: "160px",
                    overflowY: "auto",
                    backgroundColor: "var(--surface)",
                    padding: "6px"
                  }}>
                    <div style={{ fontSize: "10px", color: "var(--muted)", padding: "4px 8px" }}>검색 결과 후보 ({searchResults.length})</div>
                    {searchResults.map((res, index) => (
                      <div
                        key={index}
                        onClick={() => handleSelectSearchResult(res)}
                        style={{
                          padding: "8px",
                          borderRadius: "8px",
                          cursor: "pointer",
                          display: "flex",
                          gap: "8px",
                          alignItems: "center",
                          borderBottom: index < searchResults.length - 1 ? "1px solid var(--border)" : "none"
                        }}
                        className="search-item-hover"
                      >
                        <img src={res.coverImage} alt={res.name} style={{ width: "32px", height: "32px", objectFit: "cover", borderRadius: "6px" }} />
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
                      <img src={selectedSearchResult.coverImage} alt={selectedSearchResult.name} style={{ width: "36px", height: "36px", objectFit: "cover", borderRadius: "6px" }} />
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

      <TripNav tripId={trip.id} />
    </div>
  );
}
