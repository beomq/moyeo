"use client";

import { useState, useEffect } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { addWishlistToScheduleAction, createEqualExpenseAction, updatePlaceAction, updateScheduleAction, voteOnWishlistScheduleAction } from "@/app/actions";
import type { Trip, Place, ScheduleItem, Expense, TripMember, Photo, ScheduleVote } from "@/lib/types";
import { CustomDialog } from "@/components/CustomDialog";
import { CustomSelect } from "@/components/CustomSelect";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";
import { preparePhotoUpload } from "@/lib/photoPipeline";
import { buildLocalDateTimeWithOffset, isTimeUnspecifiedDateTime, localDateStringFromDateTime } from "@/lib/scheduleDateTime";
import { summarizeScheduleVotes } from "@/lib/scheduleWishlist";

function formatNumberWithCommas(value: string | number): string {
  const numStr = String(value).replace(/[^0-9]/g, "");
  if (!numStr) return "";
  return Number(numStr).toLocaleString("ko-KR");
}

function parseCommasToNumber(value: string): number {
  const clean = value.replace(/[^0-9]/g, "");
  return clean ? Number(clean) : 0;
}

type ScheduleDetailClientProps = {
  readonly trip: Trip;
  readonly schedule: ScheduleItem;
  readonly places: readonly Place[];
  readonly expenses: readonly Expense[];
  readonly members: readonly TripMember[];
  readonly allSchedules: readonly ScheduleItem[];
  readonly photos: readonly Photo[];
  readonly scheduleVotes: readonly ScheduleVote[];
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

type PlaceRating = {
  id: string;
  place_id: string;
  user_id: string;
  rating: number;
  created_at: string;
  profiles?: {
    name: string;
    email: string;
  } | undefined;
};

export function ScheduleDetailClient({
  trip,
  schedule,
  places,
  expenses,
  members,
  allSchedules,
  photos,
  scheduleVotes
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
  const [tempCoverImage, setTempCoverImage] = useState<string | null>(null);
  const [uploadingCover, setUploadingCover] = useState(false);
  const [ratings, setRatings] = useState<PlaceRating[]>([]);
  const [myRating, setMyRating] = useState<number>(0);
  const [loadingRatings, setLoadingRatings] = useState(false);
  const [currentUserId, setCurrentUserId] = useState<string | null>(null);
  const [isConfirmWishlistOpen, setIsConfirmWishlistOpen] = useState(false);
  const [confirmWishlistDate, setConfirmWishlistDate] = useState(trip.startDate);
  const [confirmWishlistTime, setConfirmWishlistTime] = useState("");
  const [isConfirmingWishlist, setIsConfirmingWishlist] = useState(false);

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
  const isCreator = currentUserId === localSchedule.createdBy;
  const canEditOrDelete = isOwner || isCreator;
  const isWishlist = localSchedule.status === "wishlist";
  const wishlistVoteSummary = summarizeScheduleVotes(scheduleVotes, localSchedule.id, currentUserId);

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
  let placeCoverImage = "";
  if (associatedPlace && associatedPlace.memo && associatedPlace.memo.startsWith("[coverImage:")) {
    const match = associatedPlace.memo.match(/^\[coverImage: ([^\]]+)\]/);
    if (match && match[1]) {
      placeCoverImage = match[1];
    }
  }

  const displayCoverImage = tempCoverImage || placeCoverImage;

  const [isEditModalOpen, setIsEditModalOpen] = useState(false);
  const [editTitle, setEditTitle] = useState(localSchedule.title);
  const [editMemo, setEditMemo] = useState(initialMeta.memo);

  // AM/PM, Hour, Minute helper states for edit time picker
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

  const dateBase = localSchedule.startAt ? localDateStringFromDateTime(localSchedule.startAt, trip.startDate) : trip.startDate;
  const startAtValue = buildLocalDateTimeWithOffset({ date: dateBase, time: derivedStartTime });
  const endAtValue = null;

  const editPackedDescription = JSON.stringify({
    memo: editMemo,
    links: initialMeta.links
  });
  const [localExpenses, setLocalExpenses] = useState<Expense[]>([]);
  const [localPhotos, setLocalPhotos] = useState<Photo[]>([]);
  const [selectedPhoto, setSelectedPhoto] = useState<Photo | null>(null);

  // Sync editStartTime to dropdowns ONLY ONCE when modal toggles open
  useEffect(() => {
    if (isEditModalOpen) {
      const initialTime = getIsoTimeString(localSchedule.startAt);
      if (initialTime) {
        const match = initialTime.match(/^([0-1]?[0-9]|2[0-3]):([0-5][0-9])$/);
        if (match && match[1] && match[2]) {
          let hh = parseInt(match[1]);
          const mm = match[2];
          const nextAmpm = hh >= 12 ? "PM" : "AM";
          let displayHh = hh % 12;
          if (displayHh === 0) displayHh = 12;
          setAmpm(nextAmpm);
          setHourSelect(String(displayHh));
          setMinuteSelect(mm);
        } else {
          setAmpm("");
          setHourSelect("");
          setMinuteSelect("");
        }
      } else {
        setAmpm("");
        setHourSelect("");
        setMinuteSelect("");
      }
    }
  }, [isEditModalOpen, localSchedule.startAt]);
  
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
      if (isWishlist) return;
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
  }, [isWishlist, trip.baseCurrency]);

  // Treasurer check
  let treasurerId = "";
  try {
    if (trip.description && trip.description.startsWith("{")) {
      const parsed = JSON.parse(trip.description);
      if (parsed.treasurerId) treasurerId = parsed.treasurerId;
    }
  } catch {}

  // 기본적으로 방장(owner)이 총무
  if (!treasurerId) {
    const ownerMember = members.find((m) => m.role === "owner");
    if (ownerMember) {
      treasurerId = ownerMember.id;
    }
  }
  
  const currentUser = members[0] || { id: "u-owner", name: "여행자" };
  const hasTreasurer = treasurerId !== "";
  const isUserTreasurer = !hasTreasurer || treasurerId === currentUser.id;

  // Expense Form State
  const [expTitle, setExpTitle] = useState(schedule.title);
  const [expAmountDisplay, setExpAmountDisplay] = useState("");
  const [expPaidBy, setExpPaidBy] = useState(members[0]?.id || "u-owner");
  const [expPayerType, setExpPayerType] = useState<"individual" | "shared">("individual");
  const [expUsageType, setExpUsageType] = useState<"shared" | "individual">("shared");

  // Real-time exchange rate and currency states
  const [expCurrency, setExpCurrency] = useState(trip.baseCurrency === "KRW" && trip.title.includes("Tokyo") ? "JPY" : trip.baseCurrency);
  const [expFxRate, setExpFxRate] = useState("1");

  useEffect(() => {
    if (expCurrency === trip.baseCurrency) {
      setExpFxRate("1");
    } else if (rates && rates[expCurrency]) {
      setExpFxRate((1 / rates[expCurrency]).toFixed(6));
    } else {
      if (expCurrency === "JPY") setExpFxRate(trip.baseCurrency === "KRW" ? "9.1" : "0.107");
      else if (expCurrency === "KRW") setExpFxRate(trip.baseCurrency === "JPY" ? "0.107" : "1");
      else if (expCurrency === "USD") setExpFxRate(trip.baseCurrency === "KRW" ? "1350" : "151");
      else if (expCurrency === "EUR") setExpFxRate(trip.baseCurrency === "KRW" ? "1450" : "162");
      else setExpFxRate("1");
    }
  }, [expCurrency, rates, trip.baseCurrency]);

  // Photo Form State
  const [photoFiles, setPhotoFiles] = useState<File[]>([]);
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

  useEffect(() => {
    async function loadRatings() {
      if (!associatedPlace) return;
      if (isWishlist) return;
      const supabase = createSupabaseBrowserClient();
      if (!supabase) return;
      
      setLoadingRatings(true);
      try {
        const { data, error } = await (supabase.from("place_ratings") as any)
          .select("*, profiles(name, email)")
          .eq("place_id", associatedPlace.id);

        if (error) throw error;
        if (data) {
          const mappedRatings: PlaceRating[] = (data as any[]).map((d: any) => ({
            id: d.id,
            place_id: d.place_id,
            user_id: d.user_id,
            rating: d.rating,
            created_at: d.created_at,
            profiles: d.profiles ? {
              name: d.profiles.name,
              email: d.profiles.email
            } : undefined
          }));
          setRatings(mappedRatings);

          const { data: userData } = await supabase.auth.getUser();
          if (userData && userData.user) {
            const myRatingRow = mappedRatings.find((r) => r.user_id === userData.user?.id);
            if (myRatingRow) {
              setMyRating(myRatingRow.rating);
            }
          }
        }
      } catch (err) {
        console.error("평점 로딩 실패:", err);
      } finally {
        setLoadingRatings(false);
      }
    }
    loadRatings();
  }, [associatedPlace, isWishlist]);

  async function handleRate(stars: number) {
    if (isWishlist) return;
    if (!associatedPlace) return;
    const supabase = createSupabaseBrowserClient();
    if (!supabase) {
      showAlertDialog("설정 오류", "Supabase 설정이 없어 장소 평점을 저장할 수 없습니다.");
      return;
    }

    try {
      const { data: userData } = await supabase.auth.getUser();
      if (!userData || !userData.user) {
        showAlertDialog("오류", "로그인한 사용자만 평가를 진행할 수 있습니다.");
        return;
      }

      const userId = userData.user.id;
      
      const { error } = await (supabase.from("place_ratings") as any)
        .upsert({
          place_id: associatedPlace.id,
          user_id: userId,
          rating: stars
        }, { onConflict: "place_id, user_id" });

      if (error) throw error;

      setMyRating(stars);
      
      const { data: latestRatings, error: reloadError } = await (supabase.from("place_ratings") as any)
        .select("*, profiles(name, email)")
        .eq("place_id", associatedPlace.id);

      if (reloadError) throw reloadError;
      if (latestRatings) {
        setRatings((latestRatings as any[]).map((d: any) => ({
          id: d.id,
          place_id: d.place_id,
          user_id: d.user_id,
          rating: d.rating,
          created_at: d.created_at,
          profiles: d.profiles ? {
            name: d.profiles.name,
            email: d.profiles.email
          } : undefined
        })));
      }
      showAlertDialog("평가 완료", `이 장소에 평점 ${stars}점을 매겼습니다!`);
    } catch (err: any) {
      console.error("평가 실패:", err);
      showAlertDialog("오류", `평점 등록 실패: ${err.message || "알 수 없는 에러"}`);
    }
  }

  async function handleWishlistVote(vote: boolean) {
    const formData = new FormData();
    formData.append("scheduleId", localSchedule.id);
    formData.append("tripId", trip.id);
    formData.append("vote", String(vote));
    await voteOnWishlistScheduleAction(formData);
    router.refresh();
  }

  async function handleConfirmWishlist(event: React.FormEvent) {
    event.preventDefault();
    if (!isCreator) {
      alert("작성자만 일정을 확정할 수 있습니다.");
      return;
    }
    setIsConfirmingWishlist(true);
    try {
      const formData = new FormData();
      formData.append("scheduleId", localSchedule.id);
      formData.append("tripId", trip.id);
      formData.append("date", confirmWishlistDate);
      formData.append("time", confirmWishlistTime);
      await addWishlistToScheduleAction(formData);
      setLocalSchedule((previous) => ({
        ...previous,
        status: "confirmed",
        startAt: buildLocalDateTimeWithOffset({ date: confirmWishlistDate, time: confirmWishlistTime }),
        endAt: buildLocalDateTimeWithOffset({ date: confirmWishlistDate, time: confirmWishlistTime })
      }));
      setIsConfirmWishlistOpen(false);
      router.refresh();
    } finally {
      setIsConfirmingWishlist(false);
    }
  }



  const creatorName = members.find((m) => m.id === schedule.createdBy)?.name || "여행자";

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
  const confirmWishlistDates = (() => {
    const dates: string[] = [];
    const start = new Date(trip.startDate);
    const end = new Date(trip.endDate);
    const current = new Date(start);
    while (current <= end) {
      dates.push(current.toISOString().split("T")[0] ?? trip.startDate);
      current.setDate(current.getDate() + 1);
    }
    return dates;
  })();

  function confirmWishlistDateLabel(date: string): string {
    const parsed = new Date(`${date}T00:00:00`);
    const weekday = ["일", "월", "화", "수", "목", "금", "토"][parsed.getDay()] ?? "";
    return `${parsed.getMonth() + 1}/${parsed.getDate()} (${weekday})`;
  }

  // Calculation for settlement status metrics
  const totalExpenseAmount = localExpenses.reduce((sum, e) => sum + e.totalAmount, 0);
  const unsplitExpenses = localExpenses.filter((e) => !e.settlementStatus || e.settlementStatus === "unsplit");
  const unsettledExpenses = localExpenses.filter((e) => e.settlementStatus === "unsettled");
  const settledExpenses = localExpenses.filter((e) => e.settlementStatus === "settled");

  const unsplitAmount = unsplitExpenses.reduce((sum, e) => sum + e.totalAmount, 0);
  const unsettledAmount = unsettledExpenses.reduce((sum, e) => sum + e.totalAmount, 0);
  const settledAmount = settledExpenses.reduce((sum, e) => sum + e.totalAmount, 0);

  // Handle Place Cover Photo Upload
  async function handlePlaceCoverChange(e: React.ChangeEvent<HTMLInputElement>) {
    const file = e.target.files?.[0];
    if (!file || !associatedPlace) return;

    const supabase = createSupabaseBrowserClient();
    if (!supabase) {
      showAlertDialog("설정 오류", "Supabase 설정이 없어 커버 이미지를 업로드할 수 없습니다.");
      return;
    }

    setUploadingCover(true);
    try {
      const fileExt = file.name.split(".").pop();
      const path = `trips/${trip.id}/places/${associatedPlace.id}/${Date.now()}.${fileExt}`;
      
      const { error: uploadError } = await supabase.storage
        .from("trip-assets")
        .upload(path, file, { upsert: true });

      if (uploadError) {
        throw uploadError;
      }

      // Fetch dynamic signed URL for immediate client preview
      const { data: signedData } = await supabase.storage
        .from("trip-assets")
        .createSignedUrl(path, 60 * 60);

      const signedUrl = signedData?.signedUrl || "";

      let originalMemo = associatedPlace.memo || "";
      let newMemo = "";
      if (originalMemo.startsWith("[coverImage:")) {
        newMemo = originalMemo.replace(/^\[coverImage: [^\]]+\]/, `[coverImage: ${path}]`);
      } else {
        newMemo = `[coverImage: ${path}]\n${originalMemo}`;
      }

      const formData = new FormData();
      formData.append("id", associatedPlace.id);
      formData.append("tripId", trip.id);
      formData.append("scheduleId", localSchedule.id);
      formData.append("memo", newMemo);

      await updatePlaceAction(formData);
      setTempCoverImage(signedUrl);
      router.refresh();
      showAlertDialog("완료", "장소 대표 이미지가 정상적으로 등록되었습니다!");
    } catch (err: any) {
      if (err.message === "NEXT_REDIRECT" || err.digest?.startsWith("NEXT_REDIRECT")) {
        throw err;
      }
      console.error("커버 이미지 업로드 실패:", err);
      showAlertDialog("오류", `커버 이미지 업로드 실패: ${err.message || "알 수 없는 에러"}`);
    } finally {
      setUploadingCover(false);
    }
  }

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
    if (!expTitle || !expAmountDisplay) {
      showAlertDialog("경고", "경비 내용과 금액을 모두 입력해주세요.");
      return;
    }

    const baseAmount = parseCommasToNumber(expAmountDisplay);
    
    const formData = new FormData();
    formData.append("tripId", trip.id);
    formData.append("scheduleId", localSchedule.id);
    formData.append("title", expTitle);
    formData.append("totalAmount", String(baseAmount));
    formData.append("currency", expCurrency);
    formData.append("paidBy", currentUser.id); // 결제자는 본인 고정
    formData.append("payerType", expPayerType);
    formData.append("usageType", expUsageType);
    formData.append("settlementStatus", "unsplit");
    formData.append("memo", ""); // 서버에서 다시 JSON으로 패킹하므로 여기선 빈 텍스트를 전달합니다.
    formData.append("expenseDate", dateBase);
    formData.append("fxRate", expFxRate);

    try {
      await createEqualExpenseAction(formData);
      setExpTitle(schedule.title);
      setExpAmountDisplay("");
      setIsExpenseDrawerOpen(false);
      router.refresh();
      showAlertDialog(
        "등록 완료", 
        `경비 "${expTitle}"(${expCurrency} ${baseAmount.toLocaleString()})이 등록되었습니다!`
      );
    } catch (err: any) {
      console.error(err);
      showAlertDialog("오류", "경비를 등록하는 데 실패했습니다.");
    }
  }

  // Add Photo tied directly to this Schedule
  async function handleUploadPhoto(e: React.FormEvent) {
    e.preventDefault();
    if (photoFiles.length === 0) {
      showAlertDialog("경고", "업로드할 사진 파일을 선택해주세요.");
      return;
    }

    const supabase = createSupabaseBrowserClient();
    if (supabase === null) {
      showAlertDialog("설정 오류", "Supabase 설정이 없어 사진을 업로드할 수 없습니다.");
      return;
    }

    setUploadProgress(`0 / ${photoFiles.length} 업로드 시작 중...`);
    try {
      const bucket = supabase.storage.from("trip-assets");
      const { data: userData } = await supabase.auth.getUser();
      const uploaderId = userData.user?.id || members[0]?.id || "u-owner";

      for (let i = 0; i < photoFiles.length; i++) {
        const file = photoFiles[i];
        if (!file) continue;

        setUploadProgress(`${i + 1} / ${photoFiles.length} 이미지 변환 중...`);
        const prepared = await preparePhotoUpload({ tripId: trip.id, file, uploadedAt: new Date() });
        const originalPath = prepared.plan.paths.find(c => c.kind === "original")?.path || "";
        const compressedPath = prepared.plan.paths.find(c => c.kind === "compressed")?.path || "";
        const thumbnailPath = prepared.plan.paths.find(c => c.kind === "thumbnail")?.path || "";

        setUploadProgress(`${i + 1} / ${photoFiles.length} 스토리지 업로드 중...`);
        await Promise.all([
          bucket.upload(originalPath, prepared.variants.original, { contentType: file.type }),
          bucket.upload(compressedPath, prepared.variants.compressed, { contentType: "image/webp" }),
          bucket.upload(thumbnailPath, prepared.variants.thumbnail, { contentType: "image/webp" })
        ]);

        setUploadProgress(`${i + 1} / ${photoFiles.length} 데이터베이스 기록 중...`);
        await supabase.from("photos").insert({
          id: prepared.plan.photoId,
          trip_id: trip.id,
          place_id: localSchedule.placeId || null,
          schedule_id: localSchedule.id,
          uploaded_by: uploaderId,
          thumbnail_url: thumbnailPath,
          compressed_url: compressedPath,
          original_url: originalPath,
          original_expires_at: prepared.plan.originalExpiresAt.toISOString(),
          taken_at: (prepared.exif.takenAt ?? new Date()).toISOString(),
          file_size: file.size,
          width: prepared.variants.width,
          height: prepared.variants.height
        });
      }

      setPhotoFiles([]);
      setIsPhotoDrawerOpen(false);
      setUploadProgress("");
      router.refresh();
      showAlertDialog("완료", "추억 사진들이 모두 정상적으로 업로드되었습니다!");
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
          <span className="badge" style={{ backgroundColor: "#fef3c7", color: "#d97706", fontSize: "10px", padding: "3px 8px" }}>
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
        <Link href={isWishlist ? `/trips/${trip.id}/places` : `/trips/${trip.id}/schedule`} className="back-btn" style={{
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
        {canEditOrDelete && (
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
        )}

        {displayCoverImage ? (
          <img 
            src={displayCoverImage} 
            alt={localSchedule.title} 
            style={{ width: "100%", height: "100%", objectFit: "cover" }} 
          />
        ) : (
          <div style={{
            width: "100%",
            height: "100%",
            backgroundColor: "#f3f4f6",
            display: "flex",
            flexDirection: "column",
            alignItems: "center",
            justifyContent: "center",
            gap: "8px",
            color: "var(--muted)"
          }}>
            <i className="fa-regular fa-image" style={{ fontSize: "40px", color: "var(--border)" }}></i>
            <span style={{ fontSize: "14px", fontWeight: 700 }}>등록된 대표 사진이 없습니다.</span>
          </div>
        )}

        {canEditOrDelete && associatedPlace && (
          <label style={{
            position: "absolute",
            bottom: "20px",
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
            cursor: "pointer",
            border: "none"
          }}>
            {uploadingCover ? (
              <i className="fa-solid fa-spinner fa-spin" style={{ color: "var(--fg)" }}></i>
            ) : (
              <i className="fa-solid fa-camera" style={{ color: "var(--fg)" }}></i>
            )}
            <input 
              type="file" 
              accept="image/*" 
              style={{ display: "none" }} 
              onChange={handlePlaceCoverChange} 
              disabled={uploadingCover}
            />
          </label>
        )}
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
            {isWishlist ? "미확정 장소" : (timeStr ? `${dateStr} • ${timeStr}` : dateStr)}
          </div>
          <span style={{ fontSize: "12px", color: "var(--muted)", fontWeight: 700 }}>
            👤 작성자: {creatorName}
          </span>
        </div>

        {/* Schedule Title */}
        <h1 className="place-title" style={{ fontSize: "22px", fontWeight: 900, marginBottom: "8px", color: "var(--fg)" }}>
          {localSchedule.title}
        </h1>

        {isWishlist && isCreator && (
          <button
            onClick={() => { setIsConfirmWishlistOpen(true); setConfirmWishlistDate(trip.startDate); setConfirmWishlistTime(""); }}
            className="btn-primary"
            style={{ width: "100%", marginBottom: "16px", padding: "12px", borderRadius: "12px", fontSize: "14px", fontWeight: 800 }}
          >
            <i className="fa-solid fa-calendar-check" style={{ marginRight: "6px" }}></i>일정으로 확정
          </button>
        )}

        {associatedPlace && (
          <div style={{ marginBottom: "20px" }}>
            <a 
              href={`https://www.google.com/maps/search/?api=1&query=${encodeURIComponent([associatedPlace.name, associatedPlace.address].filter(Boolean).join(" "))}`}
              target="_blank"
              rel="noopener noreferrer"
              style={{ display: "inline-flex", alignItems: "center", gap: "6px", color: "var(--accent)", fontSize: "13px", fontWeight: 700, textDecoration: "underline" }}
            >
              <i className="fa-solid fa-location-dot"></i> {associatedPlace.name} ({associatedPlace.address || "주소 없음"})
            </a>
          </div>
        )}

        {/* 3. Description Memo Card */}
        {meta.memo ? (
          <div className="card" style={{ padding: "16px", marginBottom: "24px", backgroundColor: "var(--surface)" }}>
            <h3 style={{ fontSize: "14px", fontWeight: 800, color: "var(--fg)", marginBottom: "12px" }}>방문 설명</h3>
            <p style={{ fontSize: "14px", lineHeight: "1.6", color: "var(--fg)", whiteSpace: "pre-wrap" }}>
              {meta.memo}
            </p>
          </div>
        ) : (
          <div className="card" style={{ padding: "16px", marginBottom: "24px", textAlign: "center", color: "var(--muted)", fontSize: "13px" }}>
            등록된 상세 메모가 없습니다.
          </div>
        )}

        {/* 3.5 Portal & Search Info Section (Integrated from Place details) */}
        <div style={{ marginBottom: "28px" }}>
          <h3 style={{ fontSize: "14px", fontWeight: 800, color: "var(--fg)", marginBottom: "12px" }}>포털 및 추천 정보</h3>
          <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: "10px" }}>
            <a 
              href={`https://www.youtube.com/results?search_query=${encodeURIComponent(localSchedule.title)}`} 
              target="_blank" 
              rel="noopener noreferrer" 
              style={{
                display: "flex",
                alignItems: "center",
                justifyContent: "center",
                gap: "8px",
                padding: "12px",
                borderRadius: "14px",
                border: "1px solid var(--border)",
                backgroundColor: "#fef2f2",
                color: "#FF0000",
                textDecoration: "none",
                fontSize: "12px",
                fontWeight: "bold"
              }}
            >
              <i className="fa-brands fa-youtube" style={{ fontSize: "16px" }}></i>
              유튜브 검색
            </a>
            <a 
              href={`https://search.naver.com/search.naver?query=${encodeURIComponent(localSchedule.title)}`} 
              target="_blank" 
              rel="noopener noreferrer" 
              style={{
                display: "flex",
                alignItems: "center",
                justifyContent: "center",
                gap: "8px",
                padding: "12px",
                borderRadius: "14px",
                border: "1px solid var(--border)",
                backgroundColor: "var(--accent-subtle)",
                color: "var(--accent)",
                textDecoration: "none",
                fontSize: "12px",
                fontWeight: "bold"
              }}
            >
              <i className="fa-solid fa-globe" style={{ fontSize: "14px" }}></i>
              네이버 검색
            </a>
          </div>
        </div>

        {isWishlist && (
          <div className="card" style={{ padding: "20px", marginBottom: "28px", backgroundColor: "var(--surface)" }}>
            <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "12px" }}>
              <h3 style={{ fontSize: "14px", fontWeight: 800, color: "var(--fg)" }}>동행자 투표</h3>
              <span style={{ fontSize: "12px", color: "var(--accent)", fontWeight: 700 }}>
                참여 {wishlistVoteSummary.votes.length}명
              </span>
            </div>
            <div style={{ display: "flex", gap: "8px", marginBottom: "16px" }}>
              <button
                onClick={() => handleWishlistVote(true)}
                style={{ flex: 1, padding: "12px", borderRadius: "12px", fontSize: "13px", fontWeight: 800, border: "none", background: wishlistVoteSummary.myVote === true ? "var(--accent)" : "var(--bg)", color: wishlistVoteSummary.myVote === true ? "white" : "var(--fg)", cursor: "pointer" }}
              >
                <i className="fa-solid fa-thumbs-up" style={{ marginRight: "6px" }}></i>{wishlistVoteSummary.up}
              </button>
              <button
                onClick={() => handleWishlistVote(false)}
                style={{ flex: 1, padding: "12px", borderRadius: "12px", fontSize: "13px", fontWeight: 800, border: "none", background: wishlistVoteSummary.myVote === false ? "var(--danger)" : "var(--bg)", color: wishlistVoteSummary.myVote === false ? "white" : "var(--fg)", cursor: "pointer" }}
              >
                <i className="fa-solid fa-thumbs-down" style={{ marginRight: "6px" }}></i>{wishlistVoteSummary.down}
              </button>
            </div>
            {wishlistVoteSummary.votes.length > 0 ? (
              <div style={{ display: "grid", gap: "10px" }}>
                {wishlistVoteSummary.votes.map((vote) => {
                  const member = members.find((candidate) => candidate.id === vote.userId);
                  return (
                    <div key={vote.id} style={{ display: "flex", justifyContent: "space-between", alignItems: "center", fontSize: "13px" }}>
                      <span style={{ fontWeight: 700, color: "var(--fg)" }}>{member?.name ?? "동행자"}</span>
                      <span style={{ color: vote.vote ? "var(--accent)" : "var(--danger)", fontWeight: 800 }}>
                        <i className={vote.vote ? "fa-solid fa-thumbs-up" : "fa-solid fa-thumbs-down"} style={{ marginRight: "5px" }}></i>
                        {vote.vote ? "가고싶음" : "보류"}
                      </span>
                    </div>
                  );
                })}
              </div>
            ) : (
              <div style={{ fontSize: "12px", color: "var(--muted)", textAlign: "center", padding: "10px" }}>
                아직 투표한 동행자가 없습니다.
              </div>
            )}
          </div>
        )}

        {!isWishlist && associatedPlace && (
          <div className="card" style={{ padding: "20px", marginBottom: "28px", backgroundColor: "var(--surface)" }}>
            <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "12px" }}>
              <h3 style={{ fontSize: "14px", fontWeight: 800, color: "var(--fg)" }}>동행자 평가 피드백</h3>
              <span style={{ fontSize: "12px", color: "var(--accent)", fontWeight: 700 }}>
                평균 {ratings.length > 0 ? (ratings.reduce((sum, r) => sum + r.rating, 0) / ratings.length).toFixed(1) : "0.0"} / 5.0
              </span>
            </div>

            <div style={{ textAlign: "center", marginBottom: "20px", padding: "10px 0", borderBottom: "1px dashed var(--border)" }}>
              <div style={{ fontSize: "12px", color: "var(--muted)", marginBottom: "8px" }}>이 장소는 어떠셨나요? 내 점수를 매겨주세요:</div>
              <div style={{ display: "flex", justifyContent: "center", gap: "8px" }}>
                {[1, 2, 3, 4, 5].map((stars) => {
                  const isActive = stars <= myRating;
                  return (
                    <button
                      key={stars}
                      type="button"
                      onClick={() => handleRate(stars)}
                      style={{
                        background: "none",
                        border: "none",
                        fontSize: "28px",
                        color: isActive ? "#eab308" : "var(--border)",
                        cursor: "pointer",
                        transition: "transform 0.15s ease"
                      }}
                      onMouseEnter={(e) => { e.currentTarget.style.transform = "scale(1.2)"; }}
                      onMouseLeave={(e) => { e.currentTarget.style.transform = "scale(1.0)"; }}
                    >
                      <i className={isActive ? "fa-solid fa-star" : "fa-regular fa-star"}></i>
                    </button>
                  );
                })}
              </div>
            </div>

            <div>
              <div style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", marginBottom: "10px" }}>평가 현황 ({ratings.length}명 참여)</div>
              {ratings.length > 0 ? (
                <div style={{ display: "grid", gap: "10px" }}>
                  {ratings.map((rating) => {
                    const ratingMember = members.find((m) => m.id === rating.user_id);
                    const memberName = rating.profiles?.name || ratingMember?.name || "동행자";
                    const avatarSrc = ratingMember?.avatarUrl || "https://images.unsplash.com/photo-1534528741775-53994a69daeb?q=80&w=200";

                    return (
                      <div key={rating.id} style={{ display: "flex", justifyContent: "space-between", alignItems: "center", fontSize: "13px" }}>
                        <div style={{ display: "flex", alignItems: "center", gap: "8px" }}>
                          <img
                            src={avatarSrc}
                            alt={memberName}
                            style={{ width: "24px", height: "24px", borderRadius: "50%", objectFit: "cover", backgroundColor: "var(--accent-subtle)" }}
                          />
                          <span style={{ fontWeight: 700, color: "var(--fg)" }}>{memberName}</span>
                        </div>
                        <div style={{ color: "#eab308", letterSpacing: "2px", fontSize: "12px" }}>
                          {"★".repeat(rating.rating)}
                          {"☆".repeat(5 - rating.rating)}
                        </div>
                      </div>
                    );
                  })}
                </div>
              ) : (
                <div style={{ fontSize: "12px", color: "var(--muted)", fontStyle: "italic", textAlign: "center", padding: "10px" }}>
                  아직 등록된 동행자 평가가 없습니다.
                </div>
              )}
            </div>
          </div>
        )}

        {/* 4. Youtube & Blog Links Section (Round UI + Drawer) */}
        <div style={{ marginBottom: "28px" }}>
          <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "12px" }}>
            <h3 style={{ fontSize: "14px", fontWeight: 800, color: "var(--fg)" }}>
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
                      backgroundColor: link.type === "youtube" ? "#fef2f2" : "var(--accent-subtle)",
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


        {!isWishlist && (
        <div style={{ marginBottom: "28px" }}>
          <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "12px" }}>
            <h3 style={{ fontSize: "14px", fontWeight: 800, color: "var(--fg)" }}>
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
                <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>결제 구분</label>
                <CustomSelect
                  value={expPayerType}
                  onChange={(val) => {
                    const newType = val as "individual" | "shared";
                    setExpPayerType(newType);
                    if (newType === "shared") {
                      setExpUsageType("shared"); // 공금일 때는 공동용도로 강제 고정
                    }
                  }}
                  options={[
                    { value: "individual", label: "개인돈" },
                    ...(isUserTreasurer ? [
                      { value: "shared", label: "공금 (총무 전용)" }
                    ] : [])
                  ]}
                />
              </div>

              <div className="input-group" style={{ marginBottom: "12px" }}>
                <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>지출 용도</label>
                <CustomSelect
                  value={expUsageType}
                  onChange={(val) => setExpUsageType(val as "shared" | "individual")}
                  disabled={expPayerType === "shared"} // 공금일 때는 선택 불가
                  options={[
                    { value: "shared", label: "공동 용도 (정산 대상)" },
                    { value: "individual", label: "개인 용도 (쇼핑 등)" }
                  ]}
                />
              </div>

              <div style={{ display: "grid", gridTemplateColumns: "2fr 1fr", gap: "10px", marginBottom: "12px" }}>
                <div>
                  <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>지출 금액</label>
                  <input
                    type="text"
                    inputMode="numeric"
                    placeholder="지출 금액"
                    value={expAmountDisplay}
                    onChange={(e) => setExpAmountDisplay(formatNumberWithCommas(e.target.value))}
                    style={{ padding: "10px", fontSize: "13px", borderRadius: "10px", border: "1px solid var(--border)", backgroundColor: "var(--bg)", width: "100%", height: "42px" }}
                    required
                  />
                </div>
                <div>
                  <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>통화</label>
                  <CustomSelect
                    value={expCurrency}
                    onChange={(val) => setExpCurrency(val)}
                    options={[
                      { value: "KRW", label: "KRW" },
                      { value: "JPY", label: "JPY" },
                      { value: "USD", label: "USD" },
                      { value: "EUR", label: "EUR" }
                    ]}
                  />
                </div>
              </div>

              <div style={{ display: "grid", gridTemplateColumns: "1fr", gap: "10px", marginBottom: "12px" }}>
                <div>
                  <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>결제자</label>
                  <CustomSelect
                    value={currentUser.id}
                    onChange={() => {}}
                    disabled={true}
                    options={[
                      { value: currentUser.id, label: `${currentUser.name} (본인 고정)` }
                    ]}
                  />
                </div>
              </div>

              {expCurrency !== trip.baseCurrency && (
                <div style={{ fontSize: "11px", color: "var(--muted)", marginBottom: "16px", padding: "8px 12px", backgroundColor: "var(--bg)", borderRadius: "8px" }}>
                  {rates ? (
                    <>ℹ️ 실시간 환율: 1 {expCurrency} ≈ {Number(expFxRate).toLocaleString()}{trip.baseCurrency === "KRW" ? "원" : ` ${trip.baseCurrency}`}</>
                  ) : (
                    <>⏳ 환율 로딩 중… (임시 적용: 1 {expCurrency} ≈ {Number(expFxRate).toLocaleString()}{trip.baseCurrency === "KRW" ? "원" : ` ${trip.baseCurrency}`})</>
                  )}
                </div>
              )}

              <button type="submit" className="btn-primary" style={{ width: "100%", padding: "10px", background: "var(--secondary)", fontSize: "13px" }}>
                <i className="fa-solid fa-coins"></i> 일정 사용 경비 등록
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
                      <span className="badge" style={{ fontSize: "10px", padding: "2px 6px", backgroundColor: exp.usageType === "individual" ? "var(--accent-subtle)" : "var(--secondary-subtle)", color: exp.usageType === "individual" ? "var(--accent)" : "var(--secondary)", border: "none" }}>
                        {exp.usageType === "individual" ? "개인" : "공동"}
                      </span>
                    </div>
                    <p className="text-xs text-muted" style={{ marginTop: "4px" }}>
                      결제자: {members.find((m) => m.id === exp.paidBy)?.name || "지정 안 됨"}
                    </p>
                  </div>
                  <div style={{ textAlign: "right" }}>
                    <span className="font-bold text-sm" style={{ fontFamily: "var(--font-mono)", color: "var(--fg)" }}>
                      {exp.currency} {exp.totalAmount.toLocaleString()}
                    </span>
                    <span style={{ display: "block", fontSize: "10px", color: "var(--muted)", marginTop: "2px" }}>
                      상세 보기 <i className="fa-solid fa-chevron-right" style={{ fontSize: "8px" }}></i>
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
        )}

        {!isWishlist && (
        <div style={{ marginBottom: "28px" }}>
          <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "12px" }}>
            <h3 style={{ fontSize: "14px", fontWeight: 800, color: "var(--fg)" }}>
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
              <div style={{ fontSize: "13px", fontWeight: 700, marginBottom: "12px", color: "var(--fg)" }}>📸 이 일정의 추억 사진 선택 (다중 선택 가능)</div>
              
              <div className="input-group" style={{ marginBottom: "16px" }}>
                <input 
                  id="multi-photo-input"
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
                  htmlFor="multi-photo-input"
                  className="btn-secondary"
                  style={{
                    display: "flex",
                    alignItems: "center",
                    justifyContent: "center",
                    gap: "8px",
                    padding: "12px",
                    borderRadius: "12px",
                    border: "1px dashed var(--accent)",
                    backgroundColor: "var(--accent-subtle)",
                    color: "var(--accent)",
                    fontWeight: 700,
                    cursor: "pointer",
                    textAlign: "center"
                  }}
                >
                  <i className="fa-solid fa-images" style={{ fontSize: "16px" }}></i>
                  {photoFiles.length > 0 ? `선택된 사진 변경 (${photoFiles.length}장)` : "사진 갤러리에서 선택하기"}
                </label>

                {photoFiles.length > 0 && (
                  <div style={{ marginTop: "10px", maxHeight: "100px", overflowY: "auto", fontSize: "11px", color: "var(--muted)", padding: "8px", backgroundColor: "var(--bg)", borderRadius: "8px" }}>
                    <div style={{ fontWeight: "bold", marginBottom: "4px" }}>선택된 파일 목록:</div>
                    {photoFiles.map((file, idx) => (
                      <div key={idx} style={{ textOverflow: "ellipsis", overflow: "hidden", whiteSpace: "nowrap" }}>
                        • {file.name} ({(file.size / 1024 / 1024).toFixed(2)} MB)
                      </div>
                    ))}
                  </div>
                )}
              </div>

              {uploadProgress && (
                <div style={{ fontSize: "12px", color: "var(--accent)", fontWeight: "bold", marginBottom: "12px", textAlign: "center" }}>
                  <i className="fa-solid fa-spinner fa-spin"></i> {uploadProgress}
                </div>
              )}

              <button 
                type="submit" 
                className="btn-primary" 
                style={{ width: "100%", padding: "10px", fontSize: "13px" }}
                disabled={photoFiles.length === 0}
              >
                <i className="fa-solid fa-cloud-arrow-up"></i> {photoFiles.length > 0 ? `사진 ${photoFiles.length}장 업로드 공유` : "업로드할 사진을 선택하세요"}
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
                <div key={photo.id} style={{ aspectRatio: "1", borderRadius: "12px", overflow: "hidden", position: "relative", cursor: "pointer" }} onClick={() => setSelectedPhoto(photo)}>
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
            <div className="card" style={{ padding: "30px 20px", textAlign: "center", color: "var(--muted)", fontSize: "13px", backgroundColor: "var(--surface)", display: "flex", flexDirection: "column", alignItems: "center", gap: "8px" }}>
              <i className="fa-regular fa-image" style={{ fontSize: "28px", color: "var(--border)" }}></i>
              <span>아직 공유된 추억 사진이 없습니다. 첫 번째 사진을 올려 자랑해보세요! 📸</span>
            </div>
          )}
        </div>
        )}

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
              📝 장소 정보 수정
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
              <input type="hidden" name="startAt" value={startAtValue} />

              <div className="input-group" style={{ marginBottom: "12px" }}>
                <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>장소 이름</label>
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
                  <label style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "8px" }}>시작 시간 설정 (선택 사항)</label>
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

      {isConfirmWishlistOpen && (
        <div style={{
          position: "fixed",
          inset: 0,
          backgroundColor: "rgba(0, 0, 0, 0.4)",
          backdropFilter: "blur(4px)",
          zIndex: 9000,
          display: "flex",
          alignItems: "flex-end",
          justifyContent: "center"
        }} onClick={() => setIsConfirmWishlistOpen(false)}>
          <div
            style={{
              backgroundColor: "var(--surface)",
              width: "100%",
              borderTopLeftRadius: "24px",
              borderTopRightRadius: "24px",
              padding: "24px 20px 0",
              boxShadow: "0 -20px 40px rgba(0,0,0,0.15)",
              border: "1px solid var(--border)"
            }}
            onClick={(event) => event.stopPropagation()}
          >
            <h3 style={{ fontSize: "16px", fontWeight: 900, marginBottom: "4px", color: "var(--fg)" }}>
              일정으로 확정
            </h3>
            <p style={{ fontSize: "13px", color: "var(--muted)", marginBottom: "16px" }}>{localSchedule.title}</p>
            <form onSubmit={handleConfirmWishlist}>
              <div style={{ marginBottom: "12px" }}>
                <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>날짜</label>
                <select
                  value={confirmWishlistDate}
                  onChange={(event) => setConfirmWishlistDate(event.target.value)}
                  style={{ width: "100%", padding: "10px 12px", borderRadius: "10px", border: "1px solid var(--border)", fontSize: "14px", background: "var(--bg)", color: "var(--fg)" }}
                >
                  {confirmWishlistDates.map((date) => (
                    <option key={date} value={date}>{confirmWishlistDateLabel(date)}</option>
                  ))}
                </select>
              </div>
              <div style={{ marginBottom: "16px" }}>
                <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>시간 (선택)</label>
                <input
                  type="time"
                  value={confirmWishlistTime}
                  onChange={(event) => setConfirmWishlistTime(event.target.value)}
                  style={{ width: "100%", padding: "10px 12px", borderRadius: "10px", border: "1px solid var(--border)", fontSize: "14px", background: "var(--bg)", color: "var(--fg)" }}
                />
              </div>
              <div style={{ display: "flex", gap: "8px", paddingBottom: "env(safe-area-inset-bottom, 24px)", marginBottom: "16px" }}>
                <button type="button" onClick={() => setIsConfirmWishlistOpen(false)} className="btn-secondary" style={{ flex: 1, padding: "12px" }}>취소</button>
                <button type="submit" disabled={isConfirmingWishlist} className="btn-primary" style={{ flex: 2, padding: "12px" }}>
                  {isConfirmingWishlist ? "확정 중..." : "일정 확정"}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      {/* Centered Lightbox Modal that fits image size with NO download button */}
      {selectedPhoto && (
        <div style={{
          position: "fixed",
          inset: 0,
          backgroundColor: "rgba(0, 0, 0, 0.4)",
          backdropFilter: "blur(4px)",
          zIndex: 9999,
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          padding: "20px"
        }} onClick={() => setSelectedPhoto(null)}>
          <div 
            style={{
              position: "relative",
              background: "var(--surface)",
              padding: "6px",
              borderRadius: "16px",
              boxShadow: "var(--shadow-md)",
              maxWidth: "90vw",
              maxHeight: "85vh",
              display: "inline-flex",
              flexDirection: "column",
              alignItems: "center"
            }}
            onClick={(e) => e.stopPropagation()}
          >
            <button 
              onClick={() => setSelectedPhoto(null)}
              style={{
                position: "absolute",
                top: "12px",
                right: "12px",
                width: "28px",
                height: "28px",
                borderRadius: "50%",
                background: "rgba(0,0,0,0.5)",
                color: "white",
                display: "flex",
                alignItems: "center",
                justifyContent: "center",
                cursor: "pointer",
                border: "none",
                zIndex: 10
              }}
            >
              <i className="fa-solid fa-xmark"></i>
            </button>
            <img
              src={selectedPhoto.compressedUrl}
              alt="확대 사진"
              style={{
                maxWidth: "100%",
                maxHeight: "75vh",
                objectFit: "contain",
                borderRadius: "12px"
              }}
            />
          </div>
        </div>
      )}
    </div>
  );
}
