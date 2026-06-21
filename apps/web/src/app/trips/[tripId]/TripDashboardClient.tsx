"use client";

import { useState, useEffect, useRef } from "react";
import Link from "next/link";
import { TripNav } from "@/components/TripNav";
import type { Trip, ScheduleItem, Place, Expense, TripMember } from "@/lib/types";
import { CustomDialog } from "@/components/CustomDialog";
import { CustomSelect } from "@/components/CustomSelect";
import { updateTripAction } from "@/app/actions";
import { deleteTripAction, leaveTripAction } from "@/app/deleteActions";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";
import DatePicker from "react-datepicker";
import "react-datepicker/dist/react-datepicker.css";
import { ko } from "date-fns/locale/ko";
import { readPublicSupabaseEnv } from "@/lib/env";

const COUNTRY_CURRENCY_MAP = {
  KOR: { name: "대한민국", currency: "KRW", cities: ["서울", "제주", "부산"] },
  JPN: { name: "일본", currency: "JPY", cities: ["가고시마", "도쿄", "오사카", "후쿠오카", "삿포로", "오키나와"] },
  CHN: { name: "중국", currency: "CNY", cities: ["베이징", "상하이", "청두", "광저우", "칭다오"] },
  TWN: { name: "대만", currency: "TWD", cities: ["타이베이", "가오슝", "타이중"] },
  THA: { name: "태국", currency: "THB", cities: ["방콕", "치앙마이", "푸켓"] },
  USA: { name: "미국", currency: "USD", cities: ["하와이", "뉴욕", "로스앤젤레스", "샌프란시스코"] },
  FRA: { name: "프랑스", currency: "EUR", cities: ["파리"] }
};

function currencySymbol(currency: string): string {
  return currency === "JPY" ? "¥" : currency === "USD" ? "$" : "₩";
}

type TripDashboardClientProps = {
  readonly trip: Trip;
  readonly schedules: readonly ScheduleItem[];
  readonly places: readonly Place[];
  readonly expenses: readonly Expense[];
  readonly totalBase: number;
  readonly dayNumber: number;
  readonly members: readonly TripMember[];
};

// Location inference fallback
function inferLocation(title: string, description: string) {
  const text = `${title} ${description}`.toLowerCase();
  if (text.includes("도쿄") || text.includes("tokyo")) return { country: "일본", city: "도쿄" };
  if (text.includes("오사카") || text.includes("osaka")) return { country: "일본", city: "오사카" };
  if (text.includes("후쿠오카") || text.includes("fukuoka")) return { country: "일본", city: "후쿠오카" };
  if (text.includes("삿포로") || text.includes("sapporo")) return { country: "일본", city: "삿포로" };
  if (text.includes("오키나와") || text.includes("okinawa")) return { country: "일본", city: "오키나와" };
  if (text.includes("서울") || text.includes("seoul")) return { country: "대한민국", city: "서울" };
  if (text.includes("제주") || text.includes("jeju")) return { country: "대한민국", city: "제주" };
  if (text.includes("부산") || text.includes("busan")) return { country: "대한민국", city: "부산" };
  if (text.includes("베이징") || text.includes("beijing")) return { country: "중국", city: "베이징" };
  if (text.includes("상하이") || text.includes("shanghai")) return { country: "중국", city: "상하이" };
  if (text.includes("타이베이") || text.includes("taipei")) return { country: "대만", city: "타이베이" };
  if (text.includes("방콕") || text.includes("bangkok")) return { country: "태국", city: "방콕" };
  if (text.includes("치앙마이") || text.includes("chiang mai")) return { country: "태국", city: "치앙마이" };
  if (text.includes("하와이") || text.includes("hawaii")) return { country: "미국", city: "하와이" };
  if (text.includes("뉴욕") || text.includes("new york")) return { country: "미국", city: "뉴욕" };
  if (text.includes("파리") || text.includes("paris")) return { country: "프랑스", city: "파리" };
  return { country: "일본", city: "가고시마" };
}

// City coordinates mapping helper
function getCityCoords(city: string) {
  const c = city.trim();
  if (c.includes("가고시마")) return { lat: 31.5968, lng: 130.5571 };
  if (c.includes("도쿄")) return { lat: 35.6762, lng: 139.6503 };
  if (c.includes("오사카")) return { lat: 34.6937, lng: 135.5022 };
  if (c.includes("후쿠오카")) return { lat: 33.5902, lng: 130.4017 };
  if (c.includes("삿포로")) return { lat: 43.0618, lng: 141.3545 };
  if (c.includes("오키나와")) return { lat: 26.2124, lng: 127.6809 };
  if (c.includes("서울")) return { lat: 37.5665, lng: 126.9780 };
  if (c.includes("제주")) return { lat: 33.4996, lng: 126.5312 };
  if (c.includes("부산")) return { lat: 35.1796, lng: 129.0756 };
  if (c.includes("베이징")) return { lat: 39.9042, lng: 116.4074 };
  if (c.includes("상하이")) return { lat: 31.2304, lng: 121.4737 };
  if (c.includes("청두")) return { lat: 30.5728, lng: 104.0668 };
  if (c.includes("광저우")) return { lat: 23.1291, lng: 113.2644 };
  if (c.includes("칭다오")) return { lat: 36.0671, lng: 120.3826 };
  if (c.includes("타이베이")) return { lat: 25.0330, lng: 121.5654 };
  if (c.includes("가오슝")) return { lat: 22.6273, lng: 120.3014 };
  if (c.includes("타이중")) return { lat: 24.1477, lng: 120.6736 };
  if (c.includes("방콕")) return { lat: 13.7563, lng: 100.5018 };
  if (c.includes("치앙마이")) return { lat: 18.7883, lng: 98.9853 };
  if (c.includes("푸켓")) return { lat: 7.8804, lng: 98.3923 };
  if (c.includes("뉴욕")) return { lat: 40.7128, lng: -74.0060 };
  if (c.includes("로스앤젤레스") || c.includes("LA")) return { lat: 34.0522, lng: -118.2437 };
  if (c.includes("샌프란시스코")) return { lat: 37.7749, lng: -122.4194 };
  if (c.includes("하와이") || c.includes("호놀룰루")) return { lat: 21.3069, lng: -157.8583 };
  if (c.includes("파리")) return { lat: 48.8566, lng: 2.3522 };
  return { lat: 35.6762, lng: 139.6503 }; // Default to Tokyo
}

function getWeatherDesc(code: number) {
  if (code === 0) return { text: "맑음", icon: "fa-solid fa-sun", color: "#fbbf24" };
  if (code >= 1 && code <= 3) return { text: "구름 조금", icon: "fa-solid fa-cloud-sun", color: "#fcd34d" };
  if (code === 45 || code === 48) return { text: "안개", icon: "fa-solid fa-smog", color: "var(--muted)" };
  if (code >= 51 && code <= 55) return { text: "이슬비", icon: "fa-solid fa-cloud-rain", color: "var(--accent)" };
  if (code >= 61 && code <= 65) return { text: "비", icon: "fa-solid fa-cloud-showers-heavy", color: "var(--accent)" };
  if (code >= 71 && code <= 75) return { text: "눈", icon: "fa-solid fa-snowflake", color: "#93c5fd" };
  if (code >= 80 && code <= 82) return { text: "소나기", icon: "fa-solid fa-cloud-sun-rain", color: "var(--accent)" };
  if (code === 95) return { text: "천둥번개", icon: "fa-solid fa-cloud-bolt", color: "#ef4444" };
  return { text: "흐림", icon: "fa-solid fa-cloud", color: "var(--muted)" };
}

export function TripDashboardClient({
  trip,
  schedules,
  places,
  expenses,
  totalBase,
  dayNumber,
  members
}: TripDashboardClientProps) {
  // Login user detection
  const [currentUserId, setCurrentUserId] = useState<string | null>(null);
  const [mounted, setMounted] = useState(false);

  useEffect(() => {
    setMounted(true);
    const supabase = createSupabaseBrowserClient();
    if (supabase) {
      supabase.auth.getUser().then(({ data }) => {
        if (data?.user) {
          setCurrentUserId(data.user.id);
        }
      });
    }
  }, []);

  const hasSupabase = typeof window !== "undefined" && !!readPublicSupabaseEnv();
  const currentUserRole = (!mounted || currentUserId === null)
    ? "owner"
    : (members.find((m) => m.id === currentUserId)?.role ?? "viewer");

  const isOwner = currentUserRole === "owner";
  const isViewer = currentUserRole === "viewer";

  // Weather & Exchange states
  const [weather, setWeather] = useState<{ temp: number; code: number } | null>(null);
  const [weatherTomorrow, setWeatherTomorrow] = useState<{ temp: number; code: number } | null>(null);
  const [weatherLoading, setWeatherLoading] = useState(false);
  const [rates, setRates] = useState<Record<string, number> | null>(null);
  const [ratesLoading, setRatesLoading] = useState(false);

  // Parse City & Country & Treasurer info
  let countryName = "일본";
  let cityName = "가고시마";
  let coverImageUrl = "";
  let treasurerId = "";
  try {
    if (trip.description && trip.description.startsWith("{")) {
      const parsed = JSON.parse(trip.description);
      if (parsed.country) countryName = parsed.country;
      if (parsed.city) cityName = parsed.city;
      if (parsed.coverImageUrl) coverImageUrl = parsed.coverImageUrl;
      if (parsed.treasurerId) treasurerId = parsed.treasurerId;
    } else {
      const inferred = inferLocation(trip.title, trip.description || "");
      countryName = inferred.country;
      cityName = inferred.city;
    }
  } catch {
    // Keep defaults
  }

  // 기본적으로 방장(owner)이 총무
  if (!treasurerId) {
    const ownerMember = members.find((m) => m.role === "owner");
    if (ownerMember) {
      treasurerId = ownerMember.id;
    }
  }

  const formatDateString = (d: Date) => {
    const yyyy = d.getFullYear();
    const mm = String(d.getMonth() + 1).padStart(2, "0");
    const dd = String(d.getDate()).padStart(2, "0");
    return `${yyyy}-${mm}-${dd}`;
  };

  // Edit Trip states
  const [isEditModalOpen, setIsEditModalOpen] = useState(false);
  const [isTreasurerModalOpen, setIsTreasurerModalOpen] = useState(false);
  const [isLeaveModalOpen, setIsLeaveModalOpen] = useState(false);
  const [deleteMyData, setDeleteMyData] = useState(false);
  const deleteTripFormRef = useRef<HTMLFormElement>(null);
  const leaveTripFormRef = useRef<HTMLFormElement>(null);
  const [editTitle, setEditTitle] = useState(trip.title);
  const [isInviteRoleModalOpen, setIsInviteRoleModalOpen] = useState(false);
  const [inviteRole, setInviteRole] = useState<"editor" | "viewer">("editor");

  const [editDateRange, setEditDateRange] = useState<[Date | null, Date | null]>([
    new Date(trip.startDate),
    new Date(trip.endDate)
  ]);
  const [editStartD, editEndD] = editDateRange;

  const editStartDate = editStartD ? formatDateString(editStartD) : "";
  const editEndDate = editEndD ? formatDateString(editEndD) : "";
  
  // Find initial country key
  let initialCountryKey = "JPN" as keyof typeof COUNTRY_CURRENCY_MAP;
  const matchKey = Object.entries(COUNTRY_CURRENCY_MAP).find(([key, info]) => 
    key.toLowerCase() === countryName.toLowerCase() || 
    info.name === countryName || 
    info.name.includes(countryName) || 
    countryName.includes(info.name)
  )?.[0];
  if (matchKey) {
    initialCountryKey = matchKey as any;
  }

  const [editCountry, setEditCountry] = useState<keyof typeof COUNTRY_CURRENCY_MAP>(initialCountryKey);
  const [editCity, setEditCity] = useState(cityName);
  const [editCoverImageUrl, setEditCoverImageUrl] = useState(coverImageUrl);
  const [previewCoverUrl, setPreviewCoverUrl] = useState("");
  const [editTreasurerId, setEditTreasurerId] = useState(treasurerId);
  const [uploadingCover, setUploadingCover] = useState(false);

  async function handleCoverImageChange(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    if (!file) return;

    const supabase = createSupabaseBrowserClient();
    if (!supabase) {
      showAlertDialog("설정 오류", "Supabase 설정이 없어 커버 이미지를 업로드할 수 없습니다.");
      return;
    }

    setUploadingCover(true);
    try {
      const fileExt = file.name.split(".").pop();
      const path = `trips/${trip.id}/covers/${Date.now()}.${fileExt}`;
      
      const { error: uploadError } = await supabase.storage
        .from("trip-assets")
        .upload(path, file, { upsert: true });

      if (uploadError) {
        throw uploadError;
      }

      // Fetch dynamic signed URL for immediate client-side preview
      const { data: signedData } = await supabase.storage
        .from("trip-assets")
        .createSignedUrl(path, 60 * 60);

      const signedUrl = signedData?.signedUrl || "";

      setEditCoverImageUrl(path);
      setPreviewCoverUrl(signedUrl);
    } catch (err) {
      console.error("커버 이미지 업로드 실패:", err);
      alert("커버 이미지 업로드에 실패했습니다.");
    } finally {
      setUploadingCover(false);
    }
  }

  const editCountryInfo = COUNTRY_CURRENCY_MAP[editCountry];

  function handleEditCountryChange(countryKey: keyof typeof COUNTRY_CURRENCY_MAP) {
    setEditCountry(countryKey);
    const info = COUNTRY_CURRENCY_MAP[countryKey];
    if (info && info.cities[0]) {
      setEditCity(info.cities[0]);
    }
  }

  const packedDescriptionForTripEdit = JSON.stringify({
    country: editCountryInfo.name,
    city: editCity,
    coverImageUrl: editCoverImageUrl,
    treasurerId: treasurerId
  });

  const packedDescriptionForTreasurerEdit = JSON.stringify({
    country: countryName,
    city: cityName,
    coverImageUrl: coverImageUrl,
    treasurerId: editTreasurerId
  });

  // Fetch real-time exchange rates
  useEffect(() => {
    async function fetchExchangeRates() {
      setRatesLoading(true);
      try {
        const res = await fetch("https://open.er-api.com/v6/latest/KRW");
        if (res.ok) {
          const data = await res.json();
          if (data && data.rates) {
            setRates(data.rates);
          }
        }
      } catch (err) {
        console.error("대시보드 실시간 환율 API 호출 실패:", err);
      } finally {
        setRatesLoading(false);
      }
    }
    fetchExchangeRates();
  }, [trip.baseCurrency]);

  // Fetch weather data based on city coordinates
  useEffect(() => {
    async function fetchWeather() {
      setWeatherLoading(true);
      const coords = getCityCoords(cityName);
      try {
        const tomorrow = new Date();
        tomorrow.setDate(tomorrow.getDate() + 1);
        const tomorrowStr = tomorrow.toISOString().split("T")[0];
        const url = `https://api.open-meteo.com/v1/forecast?latitude=${coords.lat}&longitude=${coords.lng}&current_weather=true&daily=temperature_2m_max,temperature_2m_min,weathercode&timezone=auto&start_date=${tomorrowStr}&end_date=${tomorrowStr}`;
        const res = await fetch(url);
        if (res.ok) {
          const data = await res.json();
          if (data?.current_weather) {
            setWeather({
              temp: data.current_weather.temperature,
              code: data.current_weather.weathercode
            });
          }
          if (data?.daily?.weathercode?.[0] !== undefined) {
            const max = data.daily.temperature_2m_max[0];
            const min = data.daily.temperature_2m_min[0];
            setWeatherTomorrow({
              temp: Math.round((max + min) / 2),
              code: data.daily.weathercode[0]
            });
          }
        }
      } catch (err) {
        console.error("날씨 API 호출 실패:", err);
      } finally {
        setWeatherLoading(false);
      }
    }
    fetchWeather();
  }, [cityName]);

  // Dynamic Shared Budget calculation based on deposits (회비 걷은 총액)
  const sharedDeposits = expenses.filter((e) => e.isDeposit === true);
  const budgetLimit = sharedDeposits.reduce((sum, e) => sum + e.amountBase, 0);
  const totalSharedExpense = expenses.filter((e) => !e.isDeposit && e.payerType === "shared").reduce((sum, e) => sum + e.amountBase, 0);

  const usagePercentage = budgetLimit > 0 ? Math.min(Math.round((totalSharedExpense / budgetLimit) * 100), 100) : 0;

  // Safely find current location and next plan from data
  const currentLocation = places[0]?.name ?? "기리시마 야끼니꾸";
  const nextPlan = schedules[0]?.title ?? "시로야마 전망대";

  // Format dates
  const formattedStart = trip.startDate.replace(/-/g, ". ");
  const formattedEnd = trip.endDate.replace(/-/g, ". ");

  // Custom Dialog state
  const [dialog, setDialog] = useState<{
    isOpen: boolean;
    type: "alert" | "confirm";
    title: string;
    message: string;
    confirmLabel?: string;
    cancelLabel?: string;
    onConfirm: () => void;
    onCancel?: () => void;
  }>({
    isOpen: false,
    type: "alert",
    title: "",
    message: "",
    onConfirm: () => {}
  });

  function showAlertDialog(title: string, message: string) {
    setDialog({
      isOpen: true,
      type: "alert",
      title,
      message,
      onConfirm: () => setDialog((prev) => ({ ...prev, isOpen: false }))
    });
  }

  // Hybrid Invitation Link Share / Copy Handler
  async function handleInviteShare(role: "editor" | "viewer") {
    const supabase = createSupabaseBrowserClient();
    if (supabase === null || currentUserId === null) {
      showAlertDialog("초대 링크 생성 실패", "로그인 또는 Supabase 설정을 확인해 주세요.");
      return;
    }

    let inviteUrl = "";
    try {
      const { data: newInvite, error: inviteError } = await supabase
        .from("trip_invites")
        .insert({
          trip_id: trip.id,
          role: role,
          created_by: currentUserId
        })
        .select("token")
        .single();

      if (inviteError === null && newInvite && newInvite.token) {
        inviteUrl = `${window.location.origin}/trips/invite/${newInvite.token}`;
      } else {
        console.error("초대장 생성 실패:", inviteError);
        showAlertDialog("초대 링크 생성 실패", "초대 링크를 다시 생성해 주세요.");
        return;
      }
    } catch (err) {
      console.error("초대 요청 오류:", err);
      showAlertDialog("초대 링크 생성 실패", "초대 링크를 다시 생성해 주세요.");
      return;
    }
    
    if (navigator.share) {
      try {
        await navigator.share({
          title: `${trip.title} 여행 초대장 ✈️`,
          text: `우리들의 여행 일정 '${trip.title}'에 초대되었습니다. 모여행(moyeo)에서 함께 확인해 보세요!`,
          url: inviteUrl
        });
      } catch (err) {
        handleCopyFallback(inviteUrl);
      }
    } else {
      handleCopyFallback(inviteUrl);
    }
  }

  function handleCopyFallback(url: string) {
    navigator.clipboard.writeText(url)
      .then(() => {
        setDialog({
          isOpen: true,
          type: "alert",
          title: "초대 링크 복사 완료 🔗",
          message: `공유 기능이 미지원되어 초대 링크를 클립보드에 복사했습니다.\n동행 친구에게 전달해 여행 계획에 참여하게 해보세요!\n\n링크: ${url}`,
          onConfirm: () => setDialog(prev => ({ ...prev, isOpen: false }))
        });
      })
      .catch(() => {
        setDialog({
          isOpen: true,
          type: "alert",
          title: "복사 실패 ❌",
          message: "링크 복사에 실패했습니다. 브라우저 권한을 확인해주세요.",
          onConfirm: () => setDialog(prev => ({ ...prev, isOpen: false }))
        });
      });
  }

  const weatherInfo = weather ? getWeatherDesc(weather.code) : null;

  function getDayDisplayText(): string {
    const today = new Date();
    const start = new Date(trip.startDate);
    const end = new Date(trip.endDate);
    today.setHours(0, 0, 0, 0);
    start.setHours(0, 0, 0, 0);
    end.setHours(0, 0, 0, 0);

    if (today < start) {
      const diffTime = start.getTime() - today.getTime();
      const diffDays = Math.ceil(diffTime / (1000 * 60 * 60 * 24));
      return `여행 시작 D-${diffDays}`;
    } else if (today > end) {
      return "여행 종료";
    } else {
      const diffTime = today.getTime() - start.getTime();
      const diffDays = Math.floor(diffTime / (1000 * 60 * 60 * 24)) + 1;
      return `여행 ${diffDays}일차`;
    }
  }

  const weatherCardStyle = {
    margin: "0 0 16px",
    padding: "20px",
    borderRadius: "20px",
    border: "1px solid var(--border)",
    boxShadow: "var(--shadow-sm)",
    backgroundColor: "var(--surface)",
    minHeight: "112px",
    display: "flex",
    alignItems: "center"
  } as const;

  return (
    <div style={{ paddingBottom: "100px" }}>
      <header className="trip-hero" style={{ padding: "44px 24px 20px" }}>
        {/* Navigation back and Action buttons */}
        <div className="flex justify-between items-center" style={{ marginBottom: "20px" }}>
          <Link href="/trips" style={{ color: "var(--muted)", fontSize: "14px", fontWeight: 700, display: "flex", alignItems: "center", gap: "6px" }}>
            <i className="fa-solid fa-chevron-left"></i> 나의 여행들
          </Link>
          <div style={{ display: "flex", gap: "8px", alignItems: "center" }}>
            <Link
              href={`/trips/${trip.id}/settings`}
              style={{
                fontSize: "13px",
                border: "1px solid var(--border)",
                padding: "5px 12px",
                borderRadius: "8px",
                backgroundColor: "var(--surface)",
                color: "var(--fg)",
                textDecoration: "none",
                display: "inline-flex",
                alignItems: "center",
                gap: "4px",
                fontWeight: 700
              }}
            >
              <i className="fa-solid fa-gear"></i> 설정
            </Link>
            {isOwner ? (
              <button
                onClick={() => setIsEditModalOpen(true)}
                className="text-muted font-bold"
                style={{
                  fontSize: "13px",
                  border: "1px solid var(--border)",
                  padding: "5px 12px",
                  borderRadius: "8px",
                  backgroundColor: "var(--surface)",
                  cursor: "pointer"
                }}
              >
                <i className="fa-solid fa-pen-to-square"></i> 여행 수정
              </button>
            ) : (
              <button
                onClick={() => setIsLeaveModalOpen(true)}
                className="text-danger font-bold"
                style={{
                  fontSize: "13px",
                  border: "1px solid var(--danger)",
                  padding: "5px 12px",
                  borderRadius: "8px",
                  backgroundColor: "#fef2f2",
                  color: "var(--danger)",
                  cursor: "pointer"
                }}
              >
                <i className="fa-solid fa-right-from-bracket"></i> 여행 나가기
              </button>
            )}
          </div>
        </div>

        <div style={{ display: "flex", justifyContent: "space-between", alignItems: "flex-end" }}>
          <div>
            <div className="badge">{getDayDisplayText()}</div>
            <h1 style={{ marginTop: "6px", fontSize: "24px", fontWeight: 900 }}>{trip.title}</h1>
            <p style={{ marginTop: "4px", fontSize: "13px", color: "var(--muted)" }}>
              <i className="fa-regular fa-calendar" style={{ marginRight: "6px" }}></i>
              {formattedStart} — {formattedEnd}
            </p>
          </div>
        </div>
      </header>

      {/* Main Container */}
      <div style={{ padding: "0 20px" }}>
        
        {/* Weather & Exchange Rate Row */}
        <div style={{ display: "flex", gap: "12px", marginBottom: "16px" }}>
          {/* Weather Card */}
          {weatherLoading ? (
            <div className="card" style={{
              flex: 1,
              height: "146px",
              borderRadius: "20px",
              border: "1px solid var(--border)",
              boxShadow: "var(--shadow-sm)",
              backgroundColor: "var(--surface)",
              display: "flex",
              alignItems: "center",
              justifyContent: "center"
            }}>
              <i className="fa-solid fa-spinner fa-spin" style={{ marginRight: "8px", color: "var(--accent)" }}></i>
            </div>
          ) : (weatherInfo && weather) ? (
            <div className="card" style={{
              flex: 1,
              height: "146px",
              padding: "16px",
              borderRadius: "20px",
              border: "1px solid var(--border)",
              boxShadow: "var(--shadow-sm)",
              backgroundColor: "var(--surface)",
              display: "flex",
              flexDirection: "column",
              justifyContent: "space-between"
            }}>
              <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
                <span style={{
                  padding: "3px 8px",
                  borderRadius: "6px",
                  fontSize: "10px",
                  fontWeight: "bold",
                  backgroundColor: "#EFF6FF",
                  color: "#2563EB"
                }}>
                  {cityName}
                </span>
                <span style={{ fontSize: "16px", color: weatherInfo.color }}>
                  <i className={weatherInfo.icon}></i>
                </span>
              </div>
              <div style={{ marginTop: "8px" }}>
                <span style={{ fontSize: "20px", fontWeight: 900, color: "var(--fg)" }}>
                  {Math.round(weather.temp)}°C {weatherInfo.text}
                </span>
              </div>
              <div style={{ fontSize: "11px", fontWeight: "bold", color: "var(--muted)", marginTop: "auto" }}>
                {weatherTomorrow && (() => {
                  const tomorrowInfo = getWeatherDesc(weatherTomorrow.code);
                  return (
                    <span>내일 {Math.round(weatherTomorrow.temp)}°C • {tomorrowInfo.text}</span>
                  );
                })()}
              </div>
            </div>
          ) : (
            <div className="card" style={{
              flex: 1,
              height: "146px",
              borderRadius: "20px",
              border: "1px solid var(--border)",
              boxShadow: "var(--shadow-sm)",
              backgroundColor: "var(--surface)",
              display: "flex",
              alignItems: "center",
              justifyContent: "center",
              color: "var(--muted)",
              fontSize: "12px"
            }}>
              날씨 정보 없음
            </div>
          )}

          {/* Exchange Rate Card */}
          {ratesLoading ? (
            <div className="card" style={{
              flex: 1,
              height: "146px",
              borderRadius: "20px",
              border: "1px solid var(--border)",
              boxShadow: "var(--shadow-sm)",
              backgroundColor: "var(--surface)",
              display: "flex",
              alignItems: "center",
              justifyContent: "center"
            }}>
              <i className="fa-solid fa-spinner fa-spin" style={{ marginRight: "8px", color: "var(--secondary)" }}></i>
            </div>
          ) : (initialCountryKey !== "KOR" && COUNTRY_CURRENCY_MAP[initialCountryKey]?.currency !== "KRW") ? (() => {
            const targetCurrency = COUNTRY_CURRENCY_MAP[initialCountryKey]?.currency || "JPY";
            let displayRate = 1;
            let isFallback = false;
            
            if (rates && rates[targetCurrency]) {
              const rate = rates[targetCurrency];
              displayRate = targetCurrency === "JPY" ? (1 / rate) * 100 : (1 / rate);
            } else {
              isFallback = true;
              if (targetCurrency === "JPY") displayRate = 900;
              else if (targetCurrency === "USD") displayRate = 1350;
              else if (targetCurrency === "EUR") displayRate = 1450;
              else if (targetCurrency === "CNY") displayRate = 185;
              else if (targetCurrency === "TWD") displayRate = 42;
              else if (targetCurrency === "THB") displayRate = 37;
            }

            const unit = targetCurrency === "JPY" ? "100 JPY" : `1 ${targetCurrency}`;
            const currencyTitle = targetCurrency === "JPY" ? "원화 대비" : "실시간 환율";
            const rateForOneKrw = rates && rates[targetCurrency] ? rates[targetCurrency].toFixed(4) : "0.0000";

            return (
              <div className="card" style={{
                flex: 1,
                height: "146px",
                padding: "16px",
                borderRadius: "20px",
                border: "1px solid var(--border)",
                boxShadow: "var(--shadow-sm)",
                backgroundColor: "var(--surface)",
                display: "flex",
                flexDirection: "column",
                justifyContent: "space-between"
              }}>
                <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
                  <span style={{
                    padding: "3px 8px",
                    borderRadius: "6px",
                    fontSize: "10px",
                    fontWeight: "bold",
                    backgroundColor: "#ECFDF5",
                    color: "#059669"
                  }}>
                    {currencyTitle}
                  </span>
                  <span style={{ fontSize: "16px", color: "#059669" }}>
                    <i className="fa-solid fa-coins"></i>
                  </span>
                </div>
                <div style={{ marginTop: "8px" }}>
                  <span style={{ fontSize: "16px", fontWeight: 900, color: "var(--fg)" }}>
                    {unit} ≈ {Math.round(displayRate).toLocaleString()}원
                  </span>
                </div>
                <div style={{ fontSize: "10px", fontWeight: "bold", color: "var(--muted)", marginTop: "auto" }}>
                  {isFallback ? "오프라인 기준 환율" : `1 KRW = ${rateForOneKrw} ${targetCurrency}`}
                </div>
              </div>
            );
          })() : (
            <div className="card" style={{
              flex: 1,
              height: "146px",
              borderRadius: "20px",
              border: "1px solid var(--border)",
              boxShadow: "var(--shadow-sm)",
              backgroundColor: "var(--surface)",
              display: "flex",
              alignItems: "center",
              justifyContent: "center",
              color: "var(--muted)",
              fontSize: "12px"
            }}>
              원화 사용 (환율 불필요)
            </div>
          )}
        </div>

        {/* Members Panel */}
        <div className="card" style={{
          margin: "0 0 16px",
          padding: "16px 20px",
          borderRadius: "20px",
          border: "1px solid var(--border)",
          boxShadow: "var(--shadow-sm)",
          backgroundColor: "var(--surface)"
        }}>
          <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "12px" }}>
            <span style={{ fontSize: "12px", fontWeight: 700, color: "var(--fg)" }}>
              여행 멤버 ({members.length}명)
            </span>
            {!isViewer && (
              <button
                onClick={() => {
                  if (isOwner) {
                    setIsInviteRoleModalOpen(true);
                  } else {
                    handleInviteShare("viewer");
                  }
                }}
                style={{
                  fontSize: "11px",
                  color: "var(--accent)",
                  padding: "4px 10px",
                  borderRadius: "6px",
                  backgroundColor: "var(--accent-subtle)",
                  fontWeight: "bold",
                  border: "none",
                  cursor: "pointer",
                  display: "flex",
                  alignItems: "center",
                  gap: "4px"
                }}
              >
                <i className="fa-solid fa-user-plus"></i> 멤버 초대
              </button>
            )}
          </div>
          <div style={{ display: "flex", gap: "12px", overflowX: "auto", paddingBottom: "4px" }}>
            {members.map((member) => (
              <div key={member.id} style={{ display: "flex", flexDirection: "column", alignItems: "center", minWidth: "50px" }}>
                {member.avatarUrl ? (
                  <img
                    src={member.avatarUrl}
                    alt={member.name}
                    style={{
                      width: "36px",
                      height: "36px",
                      borderRadius: "50%",
                      objectFit: "cover",
                      border: "2px solid var(--border)"
                    }}
                  />
                ) : (
                  <div style={{
                    width: "36px",
                    height: "36px",
                    borderRadius: "50%",
                    backgroundColor: "var(--accent-subtle)",
                    color: "var(--accent)",
                    display: "flex",
                    alignItems: "center",
                    justifyContent: "center",
                    fontWeight: "bold",
                    fontSize: "13px",
                    border: "2px solid var(--border)"
                  }}>
                    {member.name.slice(0, 1)}
                  </div>
                )}
                <span style={{ fontSize: "11px", color: "var(--fg)", marginTop: "4px", textAlign: "center", whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis", width: "50px" }}>
                  {member.name}
                </span>
                <span style={{ fontSize: "9px", color: "var(--muted)" }}>
                  {member.role === "owner" ? "여행장" : member.role === "editor" ? "메이트" : "게스트"}
                </span>
              </div>
            ))}
          </div>
        </div>

        {/* Budget Panel */}
        {!isViewer && (
          <div className="budget-card" style={{ margin: "0 0 20px", padding: "20px", borderRadius: "20px", border: "1px solid var(--border)", boxShadow: "var(--shadow-sm)" }}>
            <div className="budget-header" style={{ display: "flex", justifyContent: "space-between", marginBottom: "10px", alignItems: "center" }}>
              <div style={{ display: "flex", alignItems: "center", gap: "8px" }}>
                <div className="label font-bold" style={{ fontSize: "13px", color: "var(--fg)" }}>공금 예산 현황</div>
                {isOwner && (
                  <button 
                    onClick={() => setIsTreasurerModalOpen(true)} 
                    style={{ fontSize: "11px", color: "var(--accent)", padding: "2px 8px", borderRadius: "6px", backgroundColor: "var(--accent-subtle)", fontWeight: "bold" }}
                    title="총무 설정"
                  >
                    <i className="fa-solid fa-user-gear"></i> 총무 설정
                  </button>
                )}
              </div>
              <div className="text-accent font-bold" style={{ fontSize: "13px" }}>
                {budgetLimit > 0 ? `${usagePercentage}% 사용됨` : "회비 미입금"}
              </div>
            </div>
            <div className="budget-progress" style={{ height: "8px", borderRadius: "4px", backgroundColor: "var(--border)", overflow: "hidden", marginBottom: "12px" }}>
              <div className="budget-bar" style={{ width: `${budgetLimit > 0 ? usagePercentage : 0}%`, height: "100%", backgroundColor: "var(--accent)" }}></div>
            </div>
            <div className="flex justify-between items-center">
              <div>
                <span className="value font-bold" style={{ fontSize: "20px", color: "var(--fg)" }}>
                  {currencySymbol(trip.baseCurrency)} {totalSharedExpense.toLocaleString()}
                </span>
                <span className="text-sm text-muted">
                  {" "}
                  / 걷은 공금: {currencySymbol(trip.baseCurrency)} {budgetLimit.toLocaleString()}
                </span>
              </div>
              {budgetLimit > 0 && (
                <div className="text-xs text-muted" style={{ fontWeight: 600 }}>
                  잔액: <span style={{ color: "var(--secondary)", fontWeight: "bold" }}>{currencySymbol(trip.baseCurrency)} {(budgetLimit - totalSharedExpense).toLocaleString()}</span>
                </div>
              )}
            </div>
          </div>
        )}

        {/* Today Itinerary Quick Preview Board */}
        <div style={{
          backgroundColor: "var(--surface)",
          borderRadius: "20px",
          padding: "20px",
          border: "1px solid var(--border)",
          boxShadow: "var(--shadow-sm)"
        }}>
          <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "16px" }}>
            <h3 style={{ fontSize: "15px", fontWeight: 900, color: "var(--fg)" }}>
              📅 오늘의 일정 리스트
            </h3>
            <Link 
              href={`/trips/${trip.id}/schedule`} 
              style={{ fontSize: "11px", color: "var(--accent)", fontWeight: 700, textDecoration: "none" }}
            >
              전체 보기 <i className="fa-solid fa-chevron-right" style={{ fontSize: "8px" }}></i>
            </Link>
          </div>

          {(() => {
            // Filter today's schedules based on actual calendar date
            const todayObj = new Date();
            const yyyy = todayObj.getFullYear();
            const mm = String(todayObj.getMonth() + 1).padStart(2, "0");
            const dd = String(todayObj.getDate()).padStart(2, "0");
            const todayStr = `${yyyy}-${mm}-${dd}`;

            const isBeforeTrip = todayStr < trip.startDate;

            const todaySchedules = schedules.filter((item) => {
              if (item.status !== "confirmed" || !item.startAt) return false;
              return item.startAt.startsWith(todayStr);
            });

            // Helper to get place name
            const getPlaceName = (placeId?: string, fallbackTitle?: string): string => {
              if (!placeId) return fallbackTitle || "미지정 장소";
              const pl = places.find(p => p.id === placeId);
              return pl ? pl.name : (fallbackTitle || "미지정 장소");
            };

            if (todaySchedules.length === 0) {
              return (
                <div className="card" style={{ 
                  textAlign: "center", 
                  padding: "36px 20px", 
                  margin: "12px 0 0", 
                  borderRadius: "20px",
                  border: "1px dashed var(--border)", 
                  background: "var(--bg)",
                  boxShadow: "none"
                }}>
                  <div style={{ 
                    width: "48px", 
                    height: "48px", 
                    borderRadius: "50%", 
                    background: "var(--accent-subtle)", 
                    color: "var(--accent)", 
                    display: "flex", 
                    alignItems: "center", 
                    justifyContent: "center", 
                    margin: "0 auto 12px",
                    fontSize: "18px"
                  }}>
                    <i className={isBeforeTrip ? "fa-solid fa-plane-departure" : "fa-solid fa-calendar-xmark"}></i>
                  </div>
                  <h3 style={{ fontSize: "14px", fontWeight: 800, color: "var(--fg)", marginBottom: "4px" }}>
                    {isBeforeTrip ? "여행 시작전입니다" : "오늘 등록된 일정이 없습니다"}
                  </h3>
                  <p style={{ fontSize: "11px", color: "var(--muted)", lineHeight: "1.4", margin: 0 }}>
                    {isBeforeTrip ? "설레는 첫 일정을 기대해 주세요!" : "일정 탭에서 새로운 여행 경로를 추가해 보세요!"}
                  </p>
                </div>
              );
            }

            return (
              <div style={{ display: "flex", flexDirection: "column", gap: "12px" }}>
                {todaySchedules.slice(0, 5).map((item, idx) => {
                  let startStr = "";
                  if (item.startAt) {
                    try {
                      const start = new Date(item.startAt);
                      const isNoTime = start.getHours() === 0 && start.getMinutes() === 0;
                      if (!isNoTime) {
                        startStr = start.toLocaleTimeString("ko-KR", { hour: "2-digit", minute: "2-digit", hour12: false });
                      }
                    } catch {
                      // Ignore
                    }
                  }

                  const placeName = getPlaceName(item.placeId, item.title);

                  return (
                    <div key={item.id} style={{ display: "flex", alignItems: "center", gap: "12px" }}>
                      <div style={{
                        width: "24px",
                        height: "24px",
                        borderRadius: "50%",
                        backgroundColor: "var(--accent-subtle)",
                        color: "var(--accent)",
                        display: "flex",
                        alignItems: "center",
                        justifyContent: "center",
                        fontSize: "11px",
                        fontWeight: "bold",
                        flexShrink: 0
                      }}>
                        {idx + 1}
                      </div>
                      <div style={{ flex: 1, overflow: "hidden" }}>
                        <span className="text-sm font-bold" style={{ color: "var(--fg)", whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis", display: "block" }}>
                          {placeName}
                        </span>
                        {startStr && <span style={{ fontSize: "10px", color: "var(--muted)" }}>🕒 {startStr}</span>}
                      </div>
                      <Link 
                        href={`/trips/${trip.id}/schedule/${item.id}`}
                        style={{ fontSize: "11px", color: "var(--muted)", textDecoration: "none" }}
                      >
                        상세 <i className="fa-solid fa-chevron-right" style={{ fontSize: "8px" }}></i>
                      </Link>
                    </div>
                  );
                })}
              </div>
            );
          })()}
        </div>

      </div>

      {/* Common dialog component */}
      <CustomDialog
        isOpen={dialog.isOpen}
        type={dialog.type}
        title={dialog.title}
        message={dialog.message}
        {...(dialog.confirmLabel === undefined ? {} : { confirmLabel: dialog.confirmLabel })}
        {...(dialog.cancelLabel === undefined ? {} : { cancelLabel: dialog.cancelLabel })}
        onConfirm={dialog.onConfirm}
        onCancel={dialog.onCancel}
      />

      {/* Edit Trip Modal Sheet */}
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
              maxWidth: "400px",
              borderRadius: "28px",
              padding: "28px 24px",
              boxShadow: "0 20px 40px rgba(0,0,0,0.15)",
              border: "1px solid var(--border)",
              position: "relative",
              maxHeight: "90vh",
              overflowY: "auto"
            }}
            onClick={(e) => e.stopPropagation()}
          >
            {/* Close */}
            <button
              onClick={() => setIsEditModalOpen(false)}
              style={{
                position: "absolute",
                top: "20px",
                right: "20px",
                border: "none",
                background: "none",
                fontSize: "18px",
                color: "var(--muted)",
                cursor: "pointer"
              }}
            >
              <i className="fa-solid fa-xmark"></i>
            </button>

            <h3 style={{ fontSize: "18px", fontWeight: 900, marginBottom: "20px", color: "var(--fg)" }}>
              여행 정보 수정
            </h3>

            <form className="stacked-form" action={updateTripAction} onSubmit={() => setIsEditModalOpen(false)}>
              <input type="hidden" name="id" value={trip.id} />
              <input type="hidden" name="description" value={packedDescriptionForTripEdit} />
              <input type="hidden" name="baseCurrency" value={trip.baseCurrency} />

              <div className="input-group" style={{ marginBottom: "12px" }}>
                <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>여행 제목</label>
                <input 
                  name="title" 
                  type="text" 
                  value={editTitle}
                  onChange={(e) => setEditTitle(e.target.value)}
                  style={{ padding: "10px", borderRadius: "10px", border: "1px solid var(--border)", width: "100%", backgroundColor: "var(--bg)", fontSize: "13px" }}
                  required 
                />
              </div>

              <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: "10px", marginBottom: "12px" }}>
                <div>
                  <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>국가 (수정 불가)</label>
                  <select 
                    value={editCountry}
                    disabled
                    style={{ padding: "10px", borderRadius: "10px", border: "1px solid var(--border)", width: "100%", backgroundColor: "var(--border)", color: "var(--muted)", fontSize: "12px", height: "38px" }}
                  >
                    {Object.entries(COUNTRY_CURRENCY_MAP).map(([key, info]) => (
                      <option key={key} value={key}>{info.name}</option>
                    ))}
                  </select>
                </div>
                <div>
                  <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>도시 (수정 불가)</label>
                  <select 
                    value={editCity}
                    disabled
                    style={{ padding: "10px", borderRadius: "10px", border: "1px solid var(--border)", width: "100%", backgroundColor: "var(--border)", color: "var(--muted)", fontSize: "12px", height: "38px" }}
                  >
                    {editCountryInfo.cities.map((city) => (
                      <option key={city} value={city}>{city}</option>
                    ))}
                  </select>
                </div>
              </div>

              {/* Hidden inputs for form action submit */}
              <input type="hidden" name="startDate" value={editStartDate} />
              <input type="hidden" name="endDate" value={editEndDate} />

              <div className="input-group" style={{ marginBottom: "12px" }}>
                <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>여행 일정 수정</label>
                <div className="datepicker-input-wrapper">
                  <DatePicker
                    selectsRange={true}
                    startDate={editStartD ?? null}
                    endDate={editEndD ?? null}
                    onChange={(update) => {
                      setEditDateRange(update);
                    }}
                    dateFormat="yyyy년 MM월 dd일"
                    locale={ko}
                    placeholderText="여행 시작일과 종료일을 선택하세요"
                    className="datepicker-input-sm datepicker-input-no-icon"
                    required
                  />
                </div>
              </div>

              <div className="input-group" style={{ marginBottom: "12px" }}>
                <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>커버 이미지 업로드</label>
                <input 
                  type="file" 
                  accept="image/*"
                  onChange={handleCoverImageChange}
                  style={{ padding: "10px", borderRadius: "10px", border: "1px solid var(--border)", width: "100%", backgroundColor: "var(--bg)", fontSize: "12px" }}
                />
                {uploadingCover && (
                  <span style={{ fontSize: "11px", color: "var(--accent)", marginTop: "4px", display: "block" }}>
                    <i className="fa-solid fa-spinner fa-spin"></i> 업로드 중...
                  </span>
                )}
                {(previewCoverUrl || editCoverImageUrl) && (
                  <div style={{ marginTop: "8px", borderRadius: "8px", overflow: "hidden", height: "80px", border: "1px solid var(--border)" }}>
                    <img src={previewCoverUrl || editCoverImageUrl} alt="Cover Preview" style={{ width: "100%", height: "100%", objectFit: "cover" }} />
                  </div>
                )}
              </div>

              {/* Removed Treasurer Select Group from Edit Trip */}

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

            <form ref={deleteTripFormRef} action={deleteTripAction}>
              <input type="hidden" name="tripId" value={trip.id} />
            </form>
            <div style={{ marginTop: "18px", paddingTop: "16px", borderTop: "1px dashed var(--border)" }}>
              <p style={{ margin: "0 0 10px", fontSize: "11px", lineHeight: 1.5, color: "var(--muted)" }}>
                여행을 삭제하면 사진, 일정, 장소, 경비 기록이 모두 함께 삭제됩니다. 삭제 후에는 되돌릴 수 없습니다.
              </p>
              <button
                type="button"
                onClick={() => {
                  setDialog({
                    isOpen: true,
                    type: "confirm",
                    title: "여행 삭제",
        message: `"${trip.title}" 여행을 삭제하시겠습니까?\n사진, 일정, 장소, 경비 기록이 모두 삭제되며 되돌릴 수 없습니다.`,
                    confirmLabel: "삭제하기",
                    cancelLabel: "취소",
                    onConfirm: () => {
                      setDialog((prev) => ({ ...prev, isOpen: false }));
                      deleteTripFormRef.current?.requestSubmit();
                    },
                    onCancel: () => setDialog((prev) => ({ ...prev, isOpen: false }))
                  });
                }}
                style={{
                  width: "100%",
                  padding: "11px",
                  borderRadius: "12px",
                  border: "1px solid #fca5a5",
                  background: "#fef2f2",
                  color: "var(--danger)",
                  fontSize: "13px",
                  fontWeight: 900
                }}
              >
                여행 삭제하기
              </button>
            </div>
          </div>
        </div>
      )}

      {/* Treasurer Designation Modal */}
      {isTreasurerModalOpen && (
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
        }} onClick={() => setIsTreasurerModalOpen(false)}>
          <div 
            style={{
              backgroundColor: "var(--surface)",
              width: "100%",
              maxWidth: "400px",
              borderRadius: "28px",
              padding: "28px 24px",
              boxShadow: "0 20px 40px rgba(0,0,0,0.15)",
              border: "1px solid var(--border)",
              position: "relative"
            }}
            onClick={(e) => e.stopPropagation()}
          >
            {/* Close */}
            <button
              onClick={() => setIsTreasurerModalOpen(false)}
              style={{
                position: "absolute",
                top: "20px",
                right: "20px",
                border: "none",
                background: "none",
                fontSize: "18px",
                color: "var(--muted)",
                cursor: "pointer"
              }}
            >
              <i className="fa-solid fa-xmark"></i>
            </button>

            <h3 style={{ fontSize: "17px", fontWeight: 900, marginBottom: "20px", color: "var(--fg)", display: "flex", alignItems: "center", gap: "8px" }}>
              ⚙️ 총무 설정
            </h3>

            <form className="stacked-form" action={updateTripAction} onSubmit={() => setIsTreasurerModalOpen(false)}>
              <input type="hidden" name="id" value={trip.id} />
              <input type="hidden" name="title" value={trip.title} />
              <input type="hidden" name="startDate" value={trip.startDate} />
              <input type="hidden" name="endDate" value={trip.endDate} />
              <input type="hidden" name="baseCurrency" value={trip.baseCurrency} />
              <input type="hidden" name="description" value={packedDescriptionForTreasurerEdit} />

              <div className="input-group" style={{ marginBottom: "24px" }}>
                <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--fg)", display: "block", marginBottom: "8px" }}>여행 총무 (공금 관리자)</label>
                <CustomSelect
                  value={editTreasurerId}
                  onChange={setEditTreasurerId}
                  options={members.map((m) => ({
                    value: m.id,
                    label: m.name
                  }))}
                />
                <p style={{ fontSize: "11px", color: "var(--muted)", marginTop: "8px", lineHeight: "1.4" }}>
                  * 지정된 총무만 공동 경비를 카드로 결제하거나, 다른 멤버들에게 회비(공금)를 요청하고 승인할 수 있습니다.
                </p>
              </div>

              <div style={{ display: "flex", gap: "8px" }}>
                <button 
                  type="button" 
                  className="btn-secondary" 
                  onClick={() => setIsTreasurerModalOpen(false)}
                  style={{ flex: 1, padding: "12px", borderRadius: "12px", fontSize: "13px" }}
                >
                  취소
                </button>
                <button 
                  type="submit" 
                  className="btn-primary" 
                  style={{ flex: 2, padding: "12px", borderRadius: "12px", fontSize: "13px" }}
                >
                  설정 완료
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* Leave Trip Modal */}
      {isLeaveModalOpen && (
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
        }} onClick={() => setIsLeaveModalOpen(false)}>
          <div 
            style={{
              backgroundColor: "var(--surface)",
              width: "100%",
              maxWidth: "400px",
              borderRadius: "28px",
              padding: "28px 24px",
              boxShadow: "0 20px 40px rgba(0,0,0,0.15)",
              border: "1px solid var(--border)",
              position: "relative"
            }}
            onClick={(e) => e.stopPropagation()}
          >
            {/* Close */}
            <button
              onClick={() => setIsLeaveModalOpen(false)}
              style={{
                position: "absolute",
                top: "20px",
                right: "20px",
                border: "none",
                background: "none",
                fontSize: "18px",
                color: "var(--muted)",
                cursor: "pointer"
              }}
            >
              <i className="fa-solid fa-xmark"></i>
            </button>

            <h3 style={{ fontSize: "17px", fontWeight: 900, marginBottom: "16px", color: "var(--fg)", display: "flex", alignItems: "center", gap: "8px" }}>
              <i className="fa-solid fa-right-from-bracket" style={{ color: "var(--danger)" }}></i> 여행 나가기
            </h3>

            <p style={{ fontSize: "13px", lineHeight: "1.6", color: "var(--fg)", marginBottom: "20px" }}>
              이 여행 계획에서 정말 나가시겠습니까? 나가게 되면 해당 여행 대시보드에 더 이상 접근할 수 없습니다.
            </p>

            <form ref={leaveTripFormRef} action={leaveTripAction}>
              <input type="hidden" name="tripId" value={trip.id} />
              <input type="hidden" name="deleteMyData" value={deleteMyData ? "true" : "false"} />

              <div style={{
                backgroundColor: "var(--bg)",
                border: "1px solid var(--border)",
                borderRadius: "16px",
                padding: "16px",
                marginBottom: "24px"
              }}>
                <label style={{ display: "flex", alignItems: "flex-start", gap: "10px", cursor: "pointer", fontSize: "13px", fontWeight: 700, color: "var(--fg)" }}>
                  <input
                    type="checkbox"
                    checked={deleteMyData}
                    onChange={(e) => setDeleteMyData(e.target.checked)}
                    style={{ marginTop: "3px", width: "16px", height: "16px", cursor: "pointer" }}
                  />
                  <span>내가 등록한 데이터도 모두 삭제</span>
                </label>
                <p style={{ fontSize: "11px", color: "var(--muted)", marginTop: "6px", marginLeft: "26px", lineHeight: "1.4" }}>
                  체크 시, 이 여행에서 내가 업로드한 사진, 등록한 일정, 장소, 경비 기록이 함께 삭제됩니다.
                </p>
              </div>

              <div style={{ display: "flex", gap: "8px" }}>
                <button 
                  type="button" 
                  className="btn-secondary" 
                  onClick={() => setIsLeaveModalOpen(false)}
                  style={{ flex: 1, padding: "12px", borderRadius: "12px", fontSize: "13px" }}
                >
                  취소
                </button>
                <button 
                  type="submit" 
                  className="btn-primary" 
                  style={{ flex: 2, padding: "12px", borderRadius: "12px", fontSize: "13px", backgroundColor: "var(--danger)", border: "1px solid var(--danger)" }}
                >
                  나가기 완료
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* Invite Role Modal Sheet */}
      {isInviteRoleModalOpen && (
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
        }} onClick={() => setIsInviteRoleModalOpen(false)}>
          <div 
            style={{
              backgroundColor: "var(--surface)",
              width: "100%",
              maxWidth: "400px",
              borderRadius: "28px",
              padding: "28px 24px",
              boxShadow: "0 20px 40px rgba(0,0,0,0.15)",
              border: "1px solid var(--border)",
              position: "relative"
            }}
            onClick={(e) => e.stopPropagation()}
          >
            {/* Close */}
            <button
              onClick={() => setIsInviteRoleModalOpen(false)}
              style={{
                position: "absolute",
                top: "20px",
                right: "20px",
                border: "none",
                background: "none",
                fontSize: "18px",
                color: "var(--muted)",
                cursor: "pointer"
              }}
            >
              <i className="fa-solid fa-xmark"></i>
            </button>

            <h3 style={{ fontSize: "17px", fontWeight: 900, marginBottom: "12px", color: "var(--fg)", display: "flex", alignItems: "center", gap: "8px" }}>
              <i className="fa-solid fa-user-plus" style={{ color: "var(--accent)" }}></i> 여행 메이트 초대
            </h3>
            
            <p style={{ fontSize: "12px", color: "var(--muted)", marginBottom: "20px", lineHeight: "1.4" }}>
              초대할 링크의 권한을 선택해 주세요.
            </p>

            <div style={{ display: "flex", flexDirection: "column", gap: "12px", marginBottom: "24px" }}>
              {/* 메이트 카드 */}
              <div 
                onClick={() => setInviteRole("editor")}
                style={{
                  border: `2px solid ${inviteRole === "editor" ? "var(--accent)" : "var(--border)"}`,
                  backgroundColor: inviteRole === "editor" ? "var(--accent-subtle)" : "var(--surface)",
                  borderRadius: "16px",
                  padding: "16px",
                  cursor: "pointer",
                  transition: "all 0.2s ease"
                }}
              >
                <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "6px" }}>
                  <span style={{ fontSize: "14px", fontWeight: "bold", color: inviteRole === "editor" ? "var(--accent)" : "var(--fg)" }}>
                    메이트 (편집 권한)
                  </span>
                  <input 
                    type="radio" 
                    checked={inviteRole === "editor"} 
                    onChange={() => setInviteRole("editor")}
                    style={{ cursor: "pointer" }}
                  />
                </div>
                <p style={{ margin: 0, fontSize: "11px", color: "var(--muted)", lineHeight: "1.4" }}>
                  일정, 장소, 경비, 사진 추가 및 삭제 등 모든 편집 권한을 가집니다.
                </p>
              </div>

              {/* 구경 메이트 카드 */}
              <div 
                onClick={() => setInviteRole("viewer")}
                style={{
                  border: `2px solid ${inviteRole === "viewer" ? "var(--accent)" : "var(--border)"}`,
                  backgroundColor: inviteRole === "viewer" ? "var(--accent-subtle)" : "var(--surface)",
                  borderRadius: "16px",
                  padding: "16px",
                  cursor: "pointer",
                  transition: "all 0.2s ease"
                }}
              >
                <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "6px" }}>
                  <span style={{ fontSize: "14px", fontWeight: "bold", color: inviteRole === "viewer" ? "var(--accent)" : "var(--fg)" }}>
                    게스트 (조회 권한)
                  </span>
                  <input 
                    type="radio" 
                    checked={inviteRole === "viewer"} 
                    onChange={() => setInviteRole("viewer")}
                    style={{ cursor: "pointer" }}
                  />
                </div>
                <p style={{ margin: 0, fontSize: "11px", color: "var(--muted)", lineHeight: "1.4" }}>
                  일정을 조회하고 사진을 볼 수 있으나, 추가/삭제 및 다운로드는 제한됩니다.
                </p>
              </div>
            </div>

            <div style={{ display: "flex", gap: "8px" }}>
              <button 
                type="button" 
                className="btn-secondary" 
                onClick={() => setIsInviteRoleModalOpen(false)}
                style={{ flex: 1, padding: "12px", borderRadius: "12px", fontSize: "13px" }}
              >
                취소
              </button>
              <button 
                type="button" 
                className="btn-primary" 
                onClick={async () => {
                  setIsInviteRoleModalOpen(false);
                  await handleInviteShare(inviteRole);
                }}
                style={{ flex: 2, padding: "12px", borderRadius: "12px", fontSize: "13px", fontWeight: "bold" }}
              >
                초대 링크 복사
              </button>
            </div>
          </div>
        </div>
      )}

      <TripNav tripId={trip.id} />
    </div>
  );
}
