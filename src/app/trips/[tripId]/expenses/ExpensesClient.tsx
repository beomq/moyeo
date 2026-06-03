"use client";

import { useState, useEffect } from "react";
import Link from "next/link";
import { deleteExpenseAction } from "@/app/deleteActions";
import type { Trip, Expense, TripMember, ScheduleItem } from "@/lib/types";
import { summarizeBalances, buildSettlementTransfers } from "@/lib/settlement";
import { TripNav } from "@/components/TripNav";
import { CustomDialog } from "@/components/CustomDialog";
import { ExpenseFormModal, type OcrExpenseDraft } from "./ExpenseFormModal";

type ExpensesClientProps = {
  readonly trip: Trip;
  readonly expenses: readonly Expense[];
  readonly members: readonly TripMember[];
  readonly schedules: readonly ScheduleItem[];
  readonly ocrDraft: OcrExpenseDraft;
};

export function ExpensesClient({ trip, expenses, members, schedules, ocrDraft }: ExpensesClientProps) {
  const [activeTab, setActiveTab] = useState<"all" | "unsplit" | "unsettled" | "settled">("all");
  const [isModalOpen, setIsModalOpen] = useState(false);
  const [modalTab, setModalTab] = useState<"standard" | "ocr" | "deposit">("standard");

  let treasurerId = "";
  try {
    if (trip.description && trip.description.startsWith("{")) {
      const parsed = JSON.parse(trip.description);
      if (parsed.treasurerId) treasurerId = parsed.treasurerId;
    }
  } catch {}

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
  const computedExpenses = expenses.map((exp) => {
    if (rates && exp.currency !== trip.baseCurrency) {
      const rate = rates[exp.currency];
      if (rate) {
        // Base currency amount dynamically calculated
        // rate is how much of foreign currency equals 1 base currency.
        // e.g. base = KRW, foreign = JPY, rate = JPY/KRW = ~0.11. KRW = JPY / 0.11
        const amountBase = Math.round(exp.totalAmount / rate);
        return { ...exp, amountBase, isLiveFx: true };
      }
    }
    return { ...exp, isLiveFx: false };
  });

  // Calculate settlement balances and transfers based on computed expenses
  const balances = summarizeBalances(computedExpenses, members);
  const transfers = buildSettlementTransfers(balances);

  const currentUser = members[0] || { id: "u-owner", name: "여행자" };
  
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

  // Group filtered expenses by Schedule
  const groupedExpenses: { scheduleId: string; scheduleTitle: string; expenses: typeof computedExpenses }[] = [];

  // 1. Group for schedules
  schedules.forEach((sch) => {
    const schExpenses = filteredExpenses.filter((e) => e.scheduleId === sch.id);
    if (schExpenses.length > 0) {
      groupedExpenses.push({
        scheduleId: sch.id,
        scheduleTitle: sch.title,
        expenses: schExpenses.sort((a, b) => new Date(a.expenseDate).getTime() - new Date(b.expenseDate).getTime())
      });
    }
  });

  // 2. Group for unassociated expenses
  const unassociated = filteredExpenses.filter(
    (e) => !e.scheduleId || !schedules.some((s) => s.id === e.scheduleId)
  );
  if (unassociated.length > 0) {
    groupedExpenses.push({
      scheduleId: "unassociated",
      scheduleTitle: "공동 경비 (일정 미지정)",
      expenses: unassociated.sort((a, b) => new Date(b.expenseDate).getTime() - new Date(a.expenseDate).getTime())
    });
  }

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
        return <span className="badge" style={{ backgroundColor: "oklch(95% 0.05 70)", color: "oklch(70% 0.18 70)", fontSize: "9px" }}>송금 대기</span>;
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

  return (
    <div style={{ paddingBottom: "120px" }}>
      <header className="page-header glass" style={{ display: "flex", justifyContent: "space-between", alignItems: "center", padding: "16px 20px" }}>
        <h2 style={{ fontSize: "18px", fontWeight: 800, margin: 0 }}>정산 & 경비</h2>
        {ratesLoading && (
          <span style={{ fontSize: "11px", color: "var(--accent)", marginLeft: "auto", fontWeight: "bold" }}>
            <i className="fa-solid fa-arrows-rotate fa-spin" style={{ marginRight: "4px" }}></i>환율 동기화 중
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
          <h3 style={{ fontSize: "24px", marginBottom: "16px" }}>
            보낼 금액: ₩ {totalToSend.toLocaleString()}
          </h3>
        ) : totalToReceive > 0 ? (
          <h3 style={{ fontSize: "24px", marginBottom: "16px" }}>
            받을 금액: ₩ {totalToReceive.toLocaleString()}
          </h3>
        ) : (
          <h3 style={{ fontSize: "24px", marginBottom: "16px" }}>
            정산할 금액이 없습니다.
          </h3>
        )}

        <div className="settlement-list">
          {myTransfersToSend.map((t) => (
            <div key={`${t.fromUserId}-${t.toUserId}`} className="settlement-item">
              <span className="text-sm">To. {memberName(t.toUserId)}</span>
              <span className="font-bold">₩ {Math.round(t.amount).toLocaleString()}</span>
            </div>
          ))}
          {myTransfersToReceive.map((t) => (
            <div key={`${t.fromUserId}-${t.toUserId}`} className="settlement-item">
              <span className="text-sm">From. {memberName(t.fromUserId)} (받기)</span>
              <span className="font-bold">₩ {Math.round(t.amount).toLocaleString()}</span>
            </div>
          ))}
        </div>
      </div>

      {/* Tab toggle - Customized to support 4 settlement states */}
      <div className="tab-container" style={{ display: "flex", overflowX: "auto", padding: "8px 16px", gap: "8px", whiteSpace: "nowrap", scrollbarWidth: "none" }}>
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

      {/* Grouped expenses list by Schedule */}
      <div className="expense-list" style={{ padding: "0 16px", marginTop: "12px" }}>
        {groupedExpenses.length === 0 ? (
          <div style={{ textAlign: "center", padding: "60px 24px", color: "var(--muted)" }}>
            <i className="fa-solid fa-receipt" style={{ fontSize: "36px", marginBottom: "12px", display: "block" }}></i>
            선택한 필터 상태의 지출 내역이 없습니다.
          </div>
        ) : (
          groupedExpenses.map((group) => (
            <div 
              key={group.scheduleId} 
              style={{
                marginBottom: "20px",
                backgroundColor: "var(--surface)",
                borderRadius: "20px",
                padding: "16px",
                border: "1px solid var(--border)",
                boxShadow: "var(--shadow-sm)"
              }}
            >
              {/* Group Header */}
              <div style={{ display: "flex", alignItems: "center", gap: "8px", borderBottom: "1px solid var(--border)", paddingBottom: "10px", marginBottom: "12px" }}>
                <div style={{
                  width: "8px",
                  height: "8px",
                  borderRadius: "50%",
                  backgroundColor: group.scheduleId === "unassociated" ? "var(--muted)" : "var(--accent)"
                }} />
                <h3 style={{ fontSize: "14px", fontWeight: 800, color: "var(--fg)", margin: 0 }}>
                  {group.scheduleTitle}
                </h3>
                <span className="text-xs text-muted" style={{ marginLeft: "auto" }}>
                  {group.expenses.length}건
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
                          gap: "12px",
                          flex: 1,
                          textDecoration: "none",
                          color: "inherit",
                          overflow: "hidden"
                        }}
                      >
                        <div style={{
                          width: "36px",
                          height: "36px",
                          borderRadius: "10px",
                          backgroundColor: "var(--bg)",
                          border: "1px solid var(--border)",
                          display: "flex",
                          alignItems: "center",
                          justifyContent: "center",
                          fontSize: "14px",
                          color: "var(--muted)",
                          flexShrink: 0
                        }}>
                          <i className={getExpenseIcon(exp.title)}></i>
                        </div>
                        <div style={{ overflow: "hidden" }}>
                          <div style={{ display: "flex", alignItems: "center", gap: "6px", flexWrap: "wrap" }}>
                            <span className="text-sm font-bold" style={{ whiteSpace: "nowrap", overflow: "hidden", textOverflow: "ellipsis" }}>
                              {exp.title}
                            </span>
                            {getSettlementBadge(exp.settlementStatus, exp.payerType)}
                            <span className="badge" style={{ 
                              backgroundColor: exp.payerType === "shared" ? "var(--secondary-subtle)" : "oklch(95% 0.02 240)", 
                              color: exp.payerType === "shared" ? "var(--secondary)" : "var(--fg)", 
                              fontSize: "9px",
                              padding: "2px 6px"
                            }}>
                              {exp.payerType === "shared" ? "👥 공금" : "👤 개인"} • {exp.payMethod === "cash" ? "💵 현금" : "💳 카드"}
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
                            {exp.currency === "JPY" ? "¥" : exp.currency} {exp.totalAmount.toLocaleString()}
                          </div>
                          {exp.currency !== trip.baseCurrency && (
                            <div style={{ fontSize: "10px", color: isLiveFx ? "var(--accent)" : "var(--muted)" }}>
                              ≈ ₩ {exp.amountBase.toLocaleString()} {isLiveFx && "⚡"}
                            </div>
                          )}
                        </div>

                        {/* Trash icon for action */}
                        <button 
                          onClick={() => triggerDelete(exp.id, exp.title)}
                          style={{ 
                            color: "var(--danger)", 
                            opacity: 0.6, 
                            padding: "8px", 
                            backgroundColor: "transparent",
                            border: "none",
                            cursor: "pointer"
                          }} 
                          title="경비 삭제"
                        >
                          <i className="fa-regular fa-trash-can" style={{ fontSize: "14px" }}></i>
                        </button>
                      </div>
                    </div>
                  );
                })}
              </div>
            </div>
          ))
        )}
      </div>

      {/* Floating Add Expense Button */}
      <button
        onClick={() => setIsModalOpen(true)}
        className="btn-primary"
        style={{ position: "fixed", bottom: "100px", right: "24px", width: "60px", height: "60px", borderRadius: "30px", padding: 0 }}
      >
        <i className="fa-solid fa-plus" style={{ fontSize: "24px" }}></i>
      </button>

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
        />
      ) : null}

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
    </div>
  );
}

