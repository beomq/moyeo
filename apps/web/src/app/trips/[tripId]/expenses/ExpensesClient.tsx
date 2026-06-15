"use client";

import { useState, useEffect } from "react";
import Link from "next/link";
import { deleteExpenseAction } from "@/app/deleteActions";
import type { Trip, Expense, TripMember, ScheduleItem } from "@/lib/types";
import { summarizeBalances, buildSettlementTransfers } from "@/lib/settlement";
import { TripNav } from "@/components/TripNav";
import { CustomDialog } from "@/components/CustomDialog";
import { ExpenseFormModal, type OcrExpenseDraft } from "./ExpenseFormModal";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";
import { createDepositRequestAction, updateDepositRequestStatusAction, sendSettlementReminderAction } from "@/app/actions";
import { buildTripExpenseDateOptions, getTripExpenseDateOptionIdForDate } from "@/lib/tripDateOptions";

type ExpensesClientProps = {
  readonly trip: Trip;
  readonly expenses: readonly Expense[];
  readonly members: readonly TripMember[];
  readonly schedules: readonly ScheduleItem[];
  readonly ocrDraft: OcrExpenseDraft;
};

export function currencySymbol(currency: string): string {
  return currency === "JPY" ? "¥" : currency === "USD" ? "$" : "₩";
}

export function ExpensesClient({ trip, expenses, members, schedules, ocrDraft }: ExpensesClientProps) {
  const [activeTab, setActiveTab] = useState<"all" | "unsplit" | "unsettled" | "settled">("all");
  const [isModalOpen, setIsModalOpen] = useState(false);
  const [modalTab, setModalTab] = useState<"standard" | "ocr" | "deposit">("standard");
  const [viewMode, setViewMode] = useState<"date-group" | "latest">("date-group");

  const [localExpenses, setLocalExpenses] = useState<Expense[]>(() => [...expenses]);
  const [isSupabaseMissing, setIsSupabaseMissing] = useState(false);
  const [isRequestModalOpen, setIsRequestModalOpen] = useState(false);
  const [requestAmount, setRequestAmount] = useState<number | "">("");
  const [requestNote, setRequestNote] = useState("1차 회비 납부");

  const [currentUser, setCurrentUser] = useState<TripMember>(
    members[0] || { id: "u-owner", name: "여행자", role: "viewer", status: "accepted", uploadCount: 0 }
  );
  const [isUserLoaded, setIsUserLoaded] = useState(false);
  const [reminderDialog, setReminderDialog] = useState<{
    isOpen: boolean;
    type: "success" | "error";
    title: string;
    message: string;
  }>({ isOpen: false, type: "success", title: "", message: "" });

  function closeReminderDialog() {
    setReminderDialog(prev => ({ ...prev, isOpen: false }));
  }

  async function handleSendReminder(debtorId: string, amount: number) {
    try {
      const fd = new FormData();
      fd.append("tripId", trip.id);
      fd.append("toUserId", currentUser.id); // 채권자 (본인)
      fd.append("fromUserId", debtorId);    // 채무자 (돈 보낼 사람)
      fd.append("amount", String(amount));

      const result = await sendSettlementReminderAction(fd);

      if (result.ok) {
        setReminderDialog({
          isOpen: true,
          type: "success",
          title: "알림 전송 완료 🔔",
          message: `${memberName(debtorId)}님에게\n정산 요청 알림을 보냈습니다!`,
        });
      } else {
        const reasonMsg: Record<string, string> = {
          admin_client_missing: "서버 환경 변수가 누락되어 알림을 보낼 수 없습니다.",
          no_target_users: "알림 대상 유저 정보가 없습니다.",
          no_subscription: `${memberName(debtorId)}님이 아직 알림을 켜지 않아\n전송할 수 없습니다.\n\n상대방이 마이페이지에서 알림을 활성화해야 합니다.`,
          unauthorized: "알림을 보낼 권한이 없습니다.",
          supabase_missing: "Supabase 연결에 실패했습니다.",
        };
        const reason = result.reason ?? "";
        // edge_function_error: 구독 없음인 경우 no_subscription으로 매핑
        const normalizedReason = reason.includes("No active push subscriptions") ? "no_subscription" : reason;
        const msg = reasonMsg[normalizedReason] ?? `알림 전송에 실패했습니다.\n(${reason})`;
        setReminderDialog({
          isOpen: true,
          type: "error",
          title: "알림 전송 실패",
          message: msg,
        });
        console.error("정산 알림 실패:", result);
      }
    } catch (err: any) {
      console.error("정산 알림 발송 예외:", err);
      setReminderDialog({
        isOpen: true,
        type: "error",
        title: "오류 발생",
        message: "알림을 발송하는 도중 오류가 발생했습니다.",
      });
    }
  }


  useEffect(() => {
    const supabase = createSupabaseBrowserClient();
    if (supabase !== null) {
      supabase.auth.getUser().then(({ data: { user } }) => {
        if (user) {
          const match = members.find(m => m.id === user.id);
          if (match) {
            setCurrentUser(match);
          }
        }
        setIsUserLoaded(true);
      });
    } else {
      setIsUserLoaded(true);
    }
  }, [members]);

  useEffect(() => {
    setLocalExpenses([...expenses]);
  }, [expenses]);

  useEffect(() => {
    const supabase = createSupabaseBrowserClient();
    setIsSupabaseMissing(supabase === null);
  }, []);

  async function handleRequestStatusChange(expenseId: string, status: "pending" | "sent" | "completed") {
    if (isSupabaseMissing) {
      alert("Supabase 설정이 없어 이체 상태를 업데이트할 수 없습니다.");
      return;
    }

    try {
      const fd = new FormData();
      fd.append("tripId", trip.id);
      fd.append("expenseId", expenseId);
      fd.append("status", status);
      await updateDepositRequestStatusAction(fd);
    } catch (err) {
      console.error("이체 상태 업데이트 실패:", err);
    }
  }

  async function handleCreateDepositRequest(e: React.FormEvent) {
    e.preventDefault();
    if (!requestAmount || Number(requestAmount) <= 0) return;

    const targetMembers = members.filter(m => m.id !== currentUser.id);
    if (targetMembers.length === 0) {
      alert("요청할 멤버가 없습니다.");
      return;
    }

    if (isSupabaseMissing) {
      alert("Supabase 설정이 없어 공금 요청을 저장할 수 없습니다.");
      return;
    }

    try {
      for (const m of targetMembers) {
        const fd = new FormData();
        fd.append("tripId", trip.id);
        fd.append("amount", String(requestAmount));
        fd.append("note", `회비 요청: ${requestNote}`);
        fd.append("targetUserId", m.id);
        fd.append("expenseDate", (new Date().toISOString().split("T")[0]) ?? "");
        await createDepositRequestAction(fd);
      }
      setIsRequestModalOpen(false);
      setRequestAmount("");
    } catch (err) {
      console.error("공금 요청 실패:", err);
      alert("공금 요청 중 오류가 발생했습니다.");
    }
  }

  let treasurerId = "";
  try {
    if (trip.description && trip.description.startsWith("{")) {
      const parsed = JSON.parse(trip.description);
      if (parsed.treasurerId) treasurerId = parsed.treasurerId;
    }
  } catch {}

  const isViewer = isUserLoaded && currentUser.role === "viewer";

  // 기본적으로 방장(owner)이 총무
  if (!treasurerId) {
    const ownerMember = members.find((m) => m.role === "owner");
    if (ownerMember) {
      treasurerId = ownerMember.id;
    }
  }

  // Real-time exchange rate state
  const [rates, setRates] = useState<Record<string, number> | null>(null);
  const [ratesLoading, setRatesLoading] = useState(false);

  // Custom Dialog state
  const [deleteDialog, setDeleteDialog] = useState<{
    isOpen: boolean;
    tripId: string;
    expenseId: string;
    title: string;
  }>({
    isOpen: false,
    tripId: "",
    expenseId: "",
    title: ""
  });

  // Fetch real-time exchange rates
  useEffect(() => {
    async function fetchExchangeRates() {
      setRatesLoading(true);
      try {
        const res = await fetch(`https://open.er-api.com/v6/latest/${trip.baseCurrency}`);
        if (res.ok) {
          const data = await res.json();
          if (data && data.rates) {
            setRates(data.rates);
          }
        }
      } catch (err) {
        console.error("실시간 환율 API 호출 실패:", err);
      } finally {
        setRatesLoading(false);
      }
    }
    fetchExchangeRates();
  }, [trip.baseCurrency]);

  // Compute expenses with real-time exchange rates if available
  const computedExpenses = localExpenses.map((exp) => {
    if (rates && exp.currency !== trip.baseCurrency) {
      const rate = rates[exp.currency];
      if (rate) {
        // Base currency amount dynamically calculated
        // rate is how much of foreign currency equals 1 base currency.
        // e.g. base = KRW, foreign = JPY, rate = JPY/KRW = ~0.11. KRW = JPY / 0.11
        const amountBase = Math.round(exp.totalAmount / rate);

        // Recalculate participants' split amounts based on new amountBase
        let updatedParticipants = exp.participants;
        if (exp.participants && exp.participants.length > 0) {
          if (exp.splitType === "equal") {
            const baseShare = Math.floor(amountBase / exp.participants.length);
            const remainder = amountBase - baseShare * exp.participants.length;
            updatedParticipants = exp.participants.map((p) => ({
              ...p,
              amount: baseShare + (p.userId === exp.paidBy ? remainder : 0)
            }));
          } else {
            const oldAmountBase = exp.participants.reduce((sum, p) => sum + p.amount, 0);
            if (oldAmountBase > 0) {
              let allocatedSum = 0;
              updatedParticipants = exp.participants.map((p, pidx) => {
                let newAmount = Math.round((p.amount * amountBase) / oldAmountBase);
                allocatedSum += newAmount;
                if (pidx === exp.participants.length - 1) {
                  newAmount += (amountBase - allocatedSum);
                }
                return { ...p, amount: newAmount };
              });
            }
          }
        }

        return { 
          ...exp, 
          amountBase, 
          participants: updatedParticipants,
          isLiveFx: true 
        };
      }
    }
    return { ...exp, isLiveFx: false };
  });

  // Calculate settlement balances and transfers based on computed expenses
  const balances = summarizeBalances(computedExpenses, members);
  const transfers = buildSettlementTransfers(balances);


  
  // Dynamic Shared Budget calculation based on deposits (회비 걷은 총액)
  const sharedDeposits = computedExpenses.filter((e) => {
    if (!e.isDeposit) return false;
    if (e.memo && e.memo.startsWith("{")) {
      try {
        const parsed = JSON.parse(e.memo);
        if (parsed.isRequest) {
          return parsed.requestStatus === "completed";
        }
      } catch {}
    }
    return true; // 일반 회비 충전은 바로 합산
  });
  const budgetLimit = sharedDeposits.reduce((sum, e) => sum + e.amountBase, 0);
  const totalSharedExpense = computedExpenses.filter((e) => !e.isDeposit && e.payerType === "shared").reduce((sum, e) => sum + e.amountBase, 0);

  // Find transfers involving current user
  const myTransfersToSend = transfers.filter((t) => t.fromUserId === currentUser.id);
  const myTransfersToReceive = transfers.filter((t) => t.toUserId === currentUser.id);

  const totalToSend = myTransfersToSend.reduce((sum, t) => sum + t.amount, 0);
  const totalToReceive = myTransfersToReceive.reduce((sum, t) => sum + t.amount, 0);

  const memberName = (userId: string): string => {
    return members.find((m) => m.id === userId)?.name ?? "알 수 없음";
  };

  // Filter expenses based on active tab (settlement status: unsplit / unsettled / settled)
  const filteredExpenses = computedExpenses.filter((exp) => {
    if (activeTab === "all") return true;
    const status = exp.settlementStatus || "unsplit";
    return status === activeTab;
  });

  // 1. Build date options for the trip
  const dateOptions = buildTripExpenseDateOptions(trip.startDate, trip.endDate);

  // 2. Group filtered expenses by Date Option (결제 일자별 그룹화)
  const groupedExpenses: { 
    dateOptionId: string; 
    dateOptionLabel: string; 
    expenses: typeof computedExpenses;
    totalAmountBase: number;
    totalAmountForeign: Record<string, number>;
  }[] = [];

  dateOptions.forEach((opt) => {
    const matchedExpenses = filteredExpenses.filter((e) => {
      const gId = getTripExpenseDateOptionIdForDate(e.expenseDate, trip.startDate, trip.endDate);
      return gId === opt.id;
    });

    if (matchedExpenses.length > 0) {
      const totalAmountBase = matchedExpenses.reduce((sum, e) => sum + e.amountBase, 0);
      const totalAmountForeign: Record<string, number> = {};
      matchedExpenses.forEach((e) => {
        totalAmountForeign[e.currency] = (totalAmountForeign[e.currency] || 0) + e.totalAmount;
      });

      groupedExpenses.push({
        dateOptionId: opt.id,
        dateOptionLabel: opt.label,
        expenses: matchedExpenses.sort((a, b) => new Date(a.expenseDate).getTime() - new Date(b.expenseDate).getTime()),
        totalAmountBase,
        totalAmountForeign
      });
    }
  });

  // Get font awesome icon class depending on expense title / context
  function getExpenseIcon(title: string): string {
    const lower = title.toLowerCase();
    if (lower.includes("먹") || lower.includes("식") || lower.includes("야끼니꾸") || lower.includes("라멘") || lower.includes("카페")) {
      return "fa-solid fa-utensils";
    }
    if (lower.includes("쇼핑") || lower.includes("돈키호테") || lower.includes("마트") || lower.includes("선물")) {
      return "fa-solid fa-bag-shopping";
    }
    if (lower.includes("주유") || lower.includes("차") || lower.includes("렌트") || lower.includes("택시") || lower.includes("기차")) {
      return "fa-solid fa-gas-pump";
    }
    if (lower.includes("호텔") || lower.includes("에어비앤비") || lower.includes("숙소") || lower.includes("민박")) {
      return "fa-solid fa-hotel";
    }
    return "fa-solid fa-receipt";
  }

  function getSettlementBadge(status?: "unsplit" | "unsettled" | "settled", payerType?: "shared" | "individual") {
    if (payerType === "shared") {
      return <span className="badge" style={{ backgroundColor: "var(--secondary-subtle)", color: "var(--secondary)", fontSize: "9px" }}>🤝 공금 지출 (정산 제외)</span>;
    }
    switch (status) {
      case "settled":
        return <span className="badge" style={{ backgroundColor: "var(--secondary-subtle)", color: "var(--secondary)", fontSize: "9px" }}>정산 완료</span>;
      case "unsettled":
        return <span className="badge" style={{ backgroundColor: "#fef3c7", color: "#d97706", fontSize: "9px" }}>송금 대기</span>;
      case "unsplit":
      default:
        return <span className="badge" style={{ backgroundColor: "var(--accent-subtle)", color: "var(--accent)", fontSize: "9px" }}>미배분</span>;
    }
  }

  // Count helper for tabs
  const countAll = computedExpenses.length;
  const countUnsplit = computedExpenses.filter(e => (e.settlementStatus || "unsplit") === "unsplit").length;
  const countUnsettled = computedExpenses.filter(e => e.settlementStatus === "unsettled").length;
  const countSettled = computedExpenses.filter(e => e.settlementStatus === "settled").length;

  // Confirm delete expense
  function triggerDelete(expenseId: string, title: string) {
    setDeleteDialog({
      isOpen: true,
      tripId: trip.id,
      expenseId,
      title
    });
  }

  async function handleDeleteConfirm() {
    const { tripId, expenseId } = deleteDialog;
    setDeleteDialog((prev) => ({ ...prev, isOpen: false }));

    const formData = new FormData();
    formData.append("tripId", tripId);
    formData.append("id", expenseId);
    
    await deleteExpenseAction(formData);
  }

  const getGroupTotalText = (group: typeof groupedExpenses[number]) => {
    const currencies = Object.keys(group.totalAmountForeign);
    const isOnlyBase = currencies.length === 1 && currencies[0] === trip.baseCurrency;
    const baseSymbol = currencySymbol(trip.baseCurrency);
    
    if (isOnlyBase) {
      return `${baseSymbol} ${group.totalAmountBase.toLocaleString()}`;
    } else {
      const foreignTotalsStr = Object.entries(group.totalAmountForeign)
        .map(([curr, amt]) => `${currencySymbol(curr)} ${Math.round(amt).toLocaleString()}`)
        .join(" + ");
      return `${foreignTotalsStr} (≈ ${baseSymbol} ${group.totalAmountBase.toLocaleString()})`;
    }
  };

  const sortedLatestExpenses = [...filteredExpenses].sort(
    (a, b) => new Date(b.expenseDate).getTime() - new Date(a.expenseDate).getTime()
  );

  if (isViewer) {
    return (
      <div style={{ paddingBottom: "120px" }}>
        <header className="page-header glass" style={{ display: "flex", justifyContent: "space-between", alignItems: "center", padding: "16px 20px" }}>
          <h2 style={{ fontSize: "18px", fontWeight: 800, margin: 0 }}>정산 & 경비</h2>
        </header>
        <div style={{ padding: "80px 24px", textAlign: "center" }}>
          <div style={{ width: "64px", height: "64px", borderRadius: "50%", background: "var(--accent-subtle)", color: "var(--accent)", display: "flex", alignItems: "center", justifyContent: "center", margin: "0 auto 16px", fontSize: "24px" }}>
            <i className="fa-solid fa-lock"></i>
          </div>
          <h3 style={{ fontSize: "16px", fontWeight: 800, color: "var(--fg)", marginBottom: "8px" }}>접근 권한이 없습니다</h3>
          <p style={{ fontSize: "13px", color: "var(--muted)", lineHeight: "1.6", margin: 0 }}>
            경비 및 정산 내역은 민감한 금액 정보이므로<br />
            메이트와 여행장만 조회할 수 있습니다.
          </p>
        </div>
        <TripNav tripId={trip.id} />
      </div>
    );
  }

  return (
    <div style={{ paddingBottom: "120px" }}>
      <header className="page-header glass" style={{ display: "flex", justifyContent: "space-between", alignItems: "center", padding: "16px 20px" }}>
        <h2 style={{ fontSize: "18px", fontWeight: 800, margin: 0 }}>정산 & 경비</h2>
        {ratesLoading && (
          <span style={{ fontSize: "11px", color: "var(--accent)", marginLeft: "auto", fontWeight: "bold" }}>
            [동기화 중] 환율 동기화 중
          </span>
        )}
      </header>

      {/* Settlement summary card */}
      <div className="settlement-card" style={{ position: "relative" }}>
        {rates && (
          <div style={{ position: "absolute", top: "16px", right: "20px", fontSize: "10px", color: "rgba(255,255,255,0.7)", display: "flex", gap: "8px", alignItems: "center" }}>
            <span style={{ backgroundColor: "rgba(255,255,255,0.2)", padding: "2px 6px", borderRadius: "6px" }}>실시간 환율 적용됨</span>
          </div>
        )}
        <p className="text-xs" style={{ opacity: 0.8, marginBottom: "4px" }}>
          {currentUser.name}님의 실시간 정산 현황
        </p>
        
        {totalToSend > 0 ? (
          <div style={{ marginBottom: "16px" }}>
            <h3 style={{ fontSize: "24px", margin: 0 }}>
              보낼 금액: {currencySymbol(trip.baseCurrency)} {totalToSend.toLocaleString()}
            </h3>
            {trip.baseCurrency !== "KRW" && rates?.["KRW"] && (
              <p style={{ fontSize: "13px", opacity: 0.8, margin: "4px 0 0" }}>
                ≈ ₩{Math.round(totalToSend * (rates["KRW"] ?? 1)).toLocaleString()}
              </p>
            )}
          </div>
        ) : totalToReceive > 0 ? (
          <div style={{ marginBottom: "16px" }}>
            <h3 style={{ fontSize: "24px", margin: 0 }}>
              받을 금액: {currencySymbol(trip.baseCurrency)} {totalToReceive.toLocaleString()}
            </h3>
            {trip.baseCurrency !== "KRW" && rates?.["KRW"] && (
              <p style={{ fontSize: "13px", opacity: 0.8, margin: "4px 0 0" }}>
                ≈ ₩{Math.round(totalToReceive * (rates["KRW"] ?? 1)).toLocaleString()}
              </p>
            )}
          </div>
        ) : (
          <h3 style={{ fontSize: "24px", marginBottom: "16px" }}>
            정산할 금액이 없습니다.
          </h3>
        )}

        <div className="settlement-list">
          {myTransfersToSend.map((t) => (
            <div key={`${t.fromUserId}-${t.toUserId}`} className="settlement-item">
              <span className="text-sm">To. {memberName(t.toUserId)}</span>
              <div style={{ textAlign: "right" }}>
                <span className="font-bold">{currencySymbol(trip.baseCurrency)} {Math.round(t.amount).toLocaleString()}</span>
                {trip.baseCurrency !== "KRW" && rates?.["KRW"] && (
                  <div style={{ fontSize: "10px", opacity: 0.8 }}>≈ ₩{Math.round(t.amount * (rates["KRW"] ?? 1)).toLocaleString()}</div>
                )}
              </div>
            </div>
          ))}
          {myTransfersToReceive.map((t) => {
            const debtorId = t.fromUserId;
            const amount = t.amount;
            return (
              <div key={`${t.fromUserId}-${t.toUserId}`} className="settlement-item" style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
                <div>
                  <span className="text-sm">From. {memberName(t.fromUserId)} (받기)</span>
                  <span className="font-bold" style={{ marginLeft: "8px" }}>
                    {currencySymbol(trip.baseCurrency)} {Math.round(t.amount).toLocaleString()}
                  </span>
                </div>
                <button
                  type="button"
                  onClick={() => handleSendReminder(debtorId, amount)}
                  title="정산 요청 알림 보내기"
                  style={{
                    border: "none",
                    color: "white",
                    cursor: "pointer",
                    padding: "9px 16px",
                    display: "flex",
                    alignItems: "center",
                    gap: "6px",
                    fontSize: "13px",
                    fontWeight: 800,
                    backgroundColor: "var(--accent)",
                    borderRadius: "12px",
                    boxShadow: "var(--shadow-sm)",
                    whiteSpace: "nowrap",
                    flexShrink: 0
                  }}
                >
                  <i className="fa-regular fa-paper-plane"></i> 정산 요청
                </button>
              </div>
            );
          })}
        </div>
      </div>

      {/* 진행 중인 공금 요청 섹션 */}
      {(() => {
        const reqExpenses = computedExpenses.filter(e => {
          if (!e.isDeposit) return false;
          try {
            if (e.memo && e.memo.startsWith("{")) {
              const parsed = JSON.parse(e.memo);
              return parsed.isRequest === true;
            }
          } catch {}
          return false;
        });

        if (reqExpenses.length === 0 && currentUser.id !== treasurerId) return null;

        return (
          <div className="card expense-status-card">
            <div className="flex justify-between items-center mb-4">
              <h3 style={{ fontSize: "14px", fontWeight: 800, margin: 0, display: "flex", alignItems: "center", gap: "6px" }}>
                공금(회비) 납부 요청 현황
              </h3>
              {currentUser.id === treasurerId && !isViewer && (
                <button
                  onClick={() => setIsRequestModalOpen(true)}
                  style={{
                    fontSize: "11px",
                    color: "var(--accent)",
                    backgroundColor: "var(--accent-subtle)",
                    border: "none",
                    padding: "6px 10px",
                    borderRadius: "8px",
                    fontWeight: "bold",
                    cursor: "pointer"
                  }}
                >
                  공금 요청하기
                </button>
              )}
            </div>

            {reqExpenses.length === 0 ? (
              <p style={{ fontSize: "12px", color: "var(--muted)", textAlign: "center", margin: "10px 0" }}>
                현재 대기 중인 공금 요청 내역이 없습니다.
              </p>
            ) : (
              <div style={{ display: "grid", gap: "10px" }}>
                {reqExpenses.map((req) => {
                  let reqMeta = { note: "", requestStatus: "pending" };
                  try {
                    if (req.memo) reqMeta = JSON.parse(req.memo);
                  } catch {}

                  const reqPayerName = memberName(req.paidBy);
                  const isMyRequest = req.paidBy === currentUser.id;

                  return (
                    <div
                      key={req.id}
                      style={{
                        padding: "12px",
                        backgroundColor: "var(--surface)",
                        borderRadius: "14px",
                        border: "1px solid var(--border)",
                        display: "flex",
                        justifyContent: "space-between",
                        alignItems: "center"
                      }}
                    >
                      <div>
                        <div style={{ display: "flex", alignItems: "center", gap: "6px" }}>
                          <span style={{ fontSize: "13px", fontWeight: "bold" }}>
                            {req.title}
                          </span>
                          {reqMeta.requestStatus === "pending" && (
                            <span className="badge" style={{ backgroundColor: "var(--border)", color: "var(--muted)", fontSize: "9px" }}>이체 대기</span>
                          )}
                          {reqMeta.requestStatus === "sent" && (
                            <span className="badge" style={{ backgroundColor: "var(--accent-subtle)", color: "var(--accent)", fontSize: "9px" }}>이체 완료</span>
                          )}
                          {reqMeta.requestStatus === "completed" && (
                            <span className="badge" style={{ backgroundColor: "var(--secondary-subtle)", color: "var(--secondary)", fontSize: "9px" }}>승인 완료</span>
                          )}
                        </div>
                        <p style={{ margin: "4px 0 0", fontSize: "11px", color: "var(--muted)" }}>
                          대상: {reqPayerName} | 금액: {currencySymbol(req.currency)} {req.totalAmount.toLocaleString()}
                          {req.currency !== trip.baseCurrency && ` (≈ ${currencySymbol(trip.baseCurrency)} ${req.amountBase.toLocaleString()})`}
                        </p>
                      </div>

                      <div>
                        {/* 1. 내가 납부해야 하는 당사자인 경우 */}
                        {isMyRequest && reqMeta.requestStatus === "pending" && (
                          <div style={{ display: "flex", gap: "6px" }}>
                            <button
                              onClick={() => void handleRequestStatusChange(req.id, "sent")}
                              style={{
                                fontSize: "11px",
                                padding: "6px 10px",
                                borderRadius: "8px",
                                border: "1px solid var(--accent)",
                                backgroundColor: "var(--accent)",
                                color: "#ffffff",
                                fontWeight: "bold",
                                cursor: "pointer"
                              }}
                            >
                              이체 완료
                            </button>
                            <button
                              onClick={() => void handleRequestStatusChange(req.id, "sent")}
                              style={{
                                fontSize: "11px",
                                padding: "6px 10px",
                                borderRadius: "8px",
                                border: "1px solid var(--border)",
                                backgroundColor: "var(--surface)",
                                color: "var(--fg)",
                                fontWeight: "bold",
                                cursor: "pointer"
                              }}
                            >
                              전달 완료
                            </button>
                          </div>
                        )}

                        {isMyRequest && reqMeta.requestStatus === "sent" && (
                          <span style={{ fontSize: "11px", color: "var(--accent)", fontWeight: "bold" }}>
                            총무 승인 대기 중
                          </span>
                        )}

                        {reqMeta.requestStatus === "completed" && (
                          <span style={{ fontSize: "11px", color: "var(--secondary)", fontWeight: "bold" }}>
                            납부 완료
                          </span>
                        )}

                        {/* 2. 내가 총무이고, 다른 사람이 이체 완료했다고 보낸 경우 승인 버튼 */}
                        {currentUser.id === treasurerId && reqMeta.requestStatus === "sent" && (
                          <button
                            onClick={() => void handleRequestStatusChange(req.id, "completed")}
                            style={{
                              fontSize: "11px",
                              padding: "6px 12px",
                              borderRadius: "8px",
                              backgroundColor: "var(--secondary)",
                              color: "#ffffff",
                              border: "none",
                              fontWeight: "bold",
                              cursor: "pointer"
                            }}
                          >
                            입금 승인
                          </button>
                        )}
                        
                        {currentUser.id === treasurerId && reqMeta.requestStatus === "pending" && (
                          <span style={{ fontSize: "11px", color: "var(--muted)" }}>
                            이체 대기 중
                          </span>
                        )}
                      </div>
                    </div>
                  );
                })}
              </div>
            )}
          </div>
        );
      })()}

      {/* Tab toggle - Customized to support 4 settlement states */}
      <div className="tab-container" style={{ display: "flex", overflowX: "auto", padding: "16px 16px 0", gap: "8px", whiteSpace: "nowrap", scrollbarWidth: "none" }}>
        <button
          className={`tab-btn ${activeTab === "all" ? "active" : ""}`}
          onClick={() => setActiveTab("all")}
          style={{ padding: "8px 14px", borderRadius: "12px", fontSize: "12px", fontWeight: 700 }}
        >
          전체 ({countAll})
        </button>
        <button
          className={`tab-btn ${activeTab === "unsplit" ? "active" : ""}`}
          onClick={() => setActiveTab("unsplit")}
          style={{ padding: "8px 14px", borderRadius: "12px", fontSize: "12px", fontWeight: 700 }}
        >
          미배분 ({countUnsplit})
        </button>
        <button
          className={`tab-btn ${activeTab === "unsettled" ? "active" : ""}`}
          onClick={() => setActiveTab("unsettled")}
          style={{ padding: "8px 14px", borderRadius: "12px", fontSize: "12px", fontWeight: 700 }}
        >
          송금 대기 ({countUnsettled})
        </button>
        <button
          className={`tab-btn ${activeTab === "settled" ? "active" : ""}`}
          onClick={() => setActiveTab("settled")}
          style={{ padding: "8px 14px", borderRadius: "12px", fontSize: "12px", fontWeight: 700 }}
        >
          정산 완료 ({countSettled})
        </button>
      </div>

      {/* View Mode Segmented Control */}
      <div style={{ display: "flex", padding: "8px 16px 12px", gap: "8px" }}>
        <button
          onClick={() => setViewMode("date-group")}
          style={{
            flex: 1,
            padding: "8px 12px",
            borderRadius: "10px",
            border: "1px solid " + (viewMode === "date-group" ? "var(--accent)" : "var(--border)"),
            backgroundColor: viewMode === "date-group" ? "var(--accent-subtle)" : "var(--surface)",
            color: viewMode === "date-group" ? "var(--accent)" : "var(--muted)",
            fontSize: "12px",
            fontWeight: "bold",
            cursor: "pointer",
            textAlign: "center"
          }}
        >
          날짜별 분류
        </button>
        <button
          onClick={() => setViewMode("latest")}
          style={{
            flex: 1,
            padding: "8px 12px",
            borderRadius: "10px",
            border: "1px solid " + (viewMode === "latest" ? "var(--accent)" : "var(--border)"),
            backgroundColor: viewMode === "latest" ? "var(--accent-subtle)" : "var(--surface)",
            color: viewMode === "latest" ? "var(--accent)" : "var(--muted)",
            fontSize: "12px",
            fontWeight: "bold",
            cursor: "pointer",
            textAlign: "center"
          }}
        >
          전체 최신순
        </button>
      </div>

      {/* Grouped expenses list by Schedule */}
      <div className="expense-list" style={{ padding: "0 16px", marginTop: "4px" }}>
        {filteredExpenses.length === 0 ? (
          <div className="card" style={{ 
            textAlign: "center", 
            padding: "48px 24px", 
            margin: "20px 0", 
            borderRadius: "24px",
            border: "1px dashed var(--border)", 
            background: "var(--bg)",
            boxShadow: "none"
          }}>
            <h3 style={{ fontSize: "15px", fontWeight: 800, color: "var(--fg)", marginBottom: "6px" }}>
              등록된 지출 내역이 없습니다
            </h3>
            <p style={{ fontSize: "12px", color: "var(--muted)", lineHeight: "1.5", margin: 0 }}>
              우측 하단 플러스(+) 버튼을 눌러<br />첫 번째 경비를 추가해보세요!
            </p>
          </div>
        ) : viewMode === "date-group" ? (
          /* 1. DATE-GROUP VIEW MODE */
          groupedExpenses.map((group) => (
            <div 
              key={group.dateOptionId} 
              style={{
                marginBottom: "20px",
                backgroundColor: "var(--surface)",
                borderRadius: "20px",
                padding: "20px",
                border: "1px solid var(--border)",
                boxShadow: "var(--shadow-sm)"
              }}
            >
              {/* Group Header */}
              <div style={{ display: "flex", alignItems: "baseline", borderBottom: "1px solid var(--border)", paddingBottom: "10px", marginBottom: "12px" }}>
                <h3 style={{ fontSize: "14px", fontWeight: 800, color: "var(--fg)", margin: 0 }}>
                  {group.dateOptionLabel}
                </h3>
                <span className="text-xs text-muted" style={{ marginLeft: "8px" }}>
                  {group.expenses.length}건
                </span>
                <span className="font-bold" style={{ marginLeft: "auto", fontSize: "12px", color: "var(--accent)" }}>
                  {getGroupTotalText(group)}
                </span>
              </div>

              {/* Group Items */}
              <div style={{ display: "flex", flexDirection: "column", gap: "12px" }}>
                {group.expenses.map((exp) => {
                  const payerName = memberName(exp.paidBy);
                  const isShared = exp.splitType === "equal";
                  const isLiveFx = (exp as any).isLiveFx;

                  return (
                    <div 
                      key={exp.id} 
                      style={{ 
                        display: "flex", 
                        alignItems: "center", 
                        justifyContent: "space-between", 
                        paddingBottom: "8px", 
                        borderBottom: "1px dashed var(--border)",
                        position: "relative"
                      }}
                    >
                      <Link
                        href={`/trips/${trip.id}/expenses/${exp.id}`}
                        style={{
                          display: "flex",
                          alignItems: "center",
                          gap: "8px",
                          flex: 1,
                          textDecoration: "none",
                          color: "inherit",
                          overflow: "hidden"
                        }}
                      >
                        <div style={{ overflow: "hidden" }}>
                          <div style={{ display: "flex", alignItems: "center", gap: "6px", flexWrap: "wrap" }}>
                            <span className="text-sm font-bold" style={{ whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>
                              {exp.title}
                            </span>
                            {getSettlementBadge(exp.settlementStatus, exp.payerType)}
                            <span className="badge" style={{ 
                              backgroundColor: exp.payerType === "shared" ? "var(--secondary-subtle)" : "#f3f4f6", 
                              color: exp.payerType === "shared" ? "var(--secondary)" : "var(--fg)", 
                              fontSize: "9px",
                              padding: "2px 6px"
                            }}>
                              {exp.payerType === "shared" ? "공금" : "개인돈"} • {exp.usageType === "individual" ? "개인용도" : "공동용도"}
                            </span>
                          </div>
                          <p style={{ margin: "2px 0 0", fontSize: "11px", color: "var(--muted)" }}>
                            결제: {payerName} | {exp.payerType === "shared" ? "공금 지출" : (isShared ? "N분의 1" : "개별 항목")}
                          </p>
                        </div>
                      </Link>

                      <div style={{ display: "flex", alignItems: "center", gap: "10px" }}>
                        <div style={{ textAlign: "right" }}>
                          <div className="font-bold text-sm" style={{ color: "var(--fg)" }}>
                            {currencySymbol(exp.currency)} {exp.totalAmount.toLocaleString()}
                          </div>
                          {exp.currency !== trip.baseCurrency && (
                            <div style={{ fontSize: "10px", color: isLiveFx ? "var(--accent)" : "var(--muted)" }}>
                              ≈ {currencySymbol(trip.baseCurrency)} {exp.amountBase.toLocaleString()} {isLiveFx && "[실시간]"}
                            </div>
                          )}
                          {trip.baseCurrency !== "KRW" && rates?.["KRW"] && (
                            <div style={{ fontSize: "10px", color: "var(--muted)" }}>
                              ≈ ₩{Math.round(exp.amountBase * (rates["KRW"] ?? 1)).toLocaleString()}
                            </div>
                          )}
                        </div>

                        {/* Trash icon for action replaced with text */}
                        {!isViewer && (
                          <button 
                            onClick={() => triggerDelete(exp.id, exp.title)}
                            style={{ 
                              color: "var(--danger)", 
                              opacity: 0.7, 
                              padding: "8px", 
                              backgroundColor: "transparent",
                              border: "none",
                              cursor: "pointer",
                              display: "flex",
                              alignItems: "center",
                              justifyContent: "center"
                            }} 
                            title="경비 삭제"
                          >
                            <i className="fa-regular fa-trash-can" style={{ fontSize: "16px" }}></i>
                          </button>
                        )}
                      </div>
                    </div>
                  );
                })}
              </div>
            </div>
          ))
        ) : (
          /* 2. LATEST ALL LIST VIEW MODE */
          <div className="card" style={{ padding: "20px" }}>
            <div style={{ display: "flex", flexDirection: "column", gap: "12px" }}>
              {sortedLatestExpenses.map((exp) => {
                const payerName = memberName(exp.paidBy);
                const isShared = exp.splitType === "equal";
                const isLiveFx = (exp as any).isLiveFx;

                return (
                  <div 
                    key={exp.id} 
                    style={{ 
                      display: "flex", 
                      alignItems: "center", 
                      justifyContent: "space-between", 
                      paddingBottom: "12px", 
                      borderBottom: "1px solid var(--border)",
                      position: "relative"
                    }}
                  >
                    <Link
                      href={`/trips/${trip.id}/expenses/${exp.id}`}
                      style={{
                        display: "flex",
                        alignItems: "center",
                        gap: "8px",
                        flex: 1,
                        textDecoration: "none",
                        color: "inherit",
                        overflow: "hidden"
                      }}
                    >
                      <div style={{ overflow: "hidden" }}>
                        <div style={{ display: "flex", alignItems: "center", gap: "6px", flexWrap: "wrap" }}>
                          <span className="text-sm font-bold" style={{ whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>
                            {exp.title}
                          </span>
                          {getSettlementBadge(exp.settlementStatus, exp.payerType)}
                          <span className="badge" style={{ 
                            backgroundColor: exp.payerType === "shared" ? "var(--secondary-subtle)" : "#f3f4f6", 
                            color: exp.payerType === "shared" ? "var(--secondary)" : "var(--fg)", 
                            fontSize: "9px",
                            padding: "2px 6px"
                          }}>
                            {exp.payerType === "shared" ? "공금" : "개인돈"} • {exp.usageType === "individual" ? "개인용도" : "공동용도"}
                          </span>
                        </div>
                        <p style={{ margin: "4px 0 0", fontSize: "11px", color: "var(--muted)" }}>
                          일자: {exp.expenseDate} | 결제: {payerName} | {exp.payerType === "shared" ? "공금 지출" : (isShared ? "N분의 1" : "개별 항목")}
                        </p>
                      </div>
                    </Link>

                    <div style={{ display: "flex", alignItems: "center", gap: "10px" }}>
                      <div style={{ textAlign: "right" }}>
                        <div className="font-bold text-sm" style={{ color: "var(--fg)" }}>
                          {currencySymbol(exp.currency)} {exp.totalAmount.toLocaleString()}
                        </div>
                        {exp.currency !== trip.baseCurrency && (
                          <div style={{ fontSize: "10px", color: isLiveFx ? "var(--accent)" : "var(--muted)" }}>
                            ≈ {currencySymbol(trip.baseCurrency)} {exp.amountBase.toLocaleString()} {isLiveFx && "[실시간]"}
                          </div>
                        )}
                      </div>

                      {/* Trash icon for action replaced with text */}
                      {!isViewer && (
                        <button 
                          onClick={() => triggerDelete(exp.id, exp.title)}
                          style={{ 
                            color: "var(--danger)", 
                            opacity: 0.7, 
                            padding: "8px", 
                            backgroundColor: "transparent",
                            border: "none",
                            cursor: "pointer",
                            display: "flex",
                            alignItems: "center",
                            justifyContent: "center"
                          }} 
                          title="경비 삭제"
                        >
                          <i className="fa-regular fa-trash-can" style={{ fontSize: "16px" }}></i>
                        </button>
                      )}
                    </div>
                  </div>
                );
              })}
            </div>
          </div>
        )}
      </div>

      {/* Floating Add Expense Button */}
      {!isViewer && (
        <button
          onClick={() => setIsModalOpen(true)}
          className="btn-fab"
          style={{ bottom: "100px", right: "24px" }}
          aria-label="경비 추가"
        >
          <i className="fa-solid fa-plus"></i>
        </button>
      )}

      {/* Add Expense Slide-up Modal */}
      {isModalOpen ? (
        <ExpenseFormModal
          trip={trip}
          members={members}
          ocrDraft={ocrDraft}
          modalTab={modalTab}
          onModalTabChange={setModalTab}
          onClose={() => setIsModalOpen(false)}
          schedules={schedules}
          treasurerId={treasurerId}
          currentUserId={currentUser.id}
        />
      ) : null}

      <TripNav tripId={trip.id} />

      {/* Request Shared Budget Modal */}
      {isRequestModalOpen && (
        <div style={{
          position: "fixed",
          inset: 0,
          backgroundColor: "rgba(0, 0, 0, 0.4)",
          backdropFilter: "blur(6px)",
          zIndex: 2000,
          display: "flex",
          alignItems: "flex-end",
          justifyContent: "center"
        }} onClick={() => setIsRequestModalOpen(false)}>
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
                <h2 style={{ fontSize: "17px", fontWeight: 900 }}>공금 회비 요청하기</h2>
              </div>
              <button onClick={() => setIsRequestModalOpen(false)} style={{ fontSize: "16px", color: "var(--muted)", fontWeight: "bold" }}>
                X
              </button>
            </div>

            <form onSubmit={handleCreateDepositRequest} className="stacked-form">
              <div className="input-group">
                <label>인당 요청 금액 (원)</label>
                <input
                  type="number"
                  placeholder="예: 50000"
                  value={requestAmount}
                  onChange={(e) => setRequestAmount(e.target.value !== "" ? Number(e.target.value) : "")}
                  style={{ padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%" }}
                  required
                />
              </div>

              <div className="input-group">
                <label>회비 명칭 / 메모</label>
                <input
                  type="text"
                  placeholder="예: 1차 회비 납부, 렌트카 회비"
                  value={requestNote}
                  onChange={(e) => setRequestNote(e.target.value)}
                  style={{ padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%" }}
                  required
                />
              </div>

              <p style={{ fontSize: "11px", color: "var(--muted)", marginBottom: "16px", lineHeight: "1.4" }}>
                * 나를 제외한 전체 여행 멤버들에게 각각 납부 요청이 생성됩니다.<br/>
                * 멤버들이 [이체 완료]를 누르고 내가 승인하면 실제 공금 예산으로 합산됩니다.
              </p>

              <button className="btn-primary" type="submit" style={{ width: "100%", height: "50px", borderRadius: "12px", fontSize: "15px", fontWeight: 800 }}>
                요청 전송
              </button>
            </form>
          </div>
        </div>
      )}

      <TripNav tripId={trip.id} />

      {/* Custom Dialog for Delete Confirmation */}
      <CustomDialog
        isOpen={deleteDialog.isOpen}
        type="confirm"
        title="경비 삭제"
        message={`"${deleteDialog.title}" 지출 내역을 정말 삭제하시겠습니까?`}
        confirmLabel="삭제"
        cancelLabel="취소"
        onConfirm={handleDeleteConfirm}
        onCancel={() => setDeleteDialog((prev) => ({ ...prev, isOpen: false }))}
      />

      {/* Custom Dialog for Settlement Reminder Result */}
      <CustomDialog
        isOpen={reminderDialog.isOpen}
        type={reminderDialog.type}
        title={reminderDialog.title}
        message={reminderDialog.message}
        confirmLabel="확인"
        onConfirm={closeReminderDialog}
      />
    </div>
  );
}

