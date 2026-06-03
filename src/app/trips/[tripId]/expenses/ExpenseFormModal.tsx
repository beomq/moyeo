"use client";

import { useEffect, useMemo, useState } from "react";
import { createEqualExpenseAction } from "@/app/actions";
import type { Trip, TripMember, ScheduleItem } from "@/lib/types";
import { buildTripExpenseDateOptions, getTripExpenseDateOptionId, getTripExpenseDateOptionIdForDate, resolveTripExpenseDateOptionDate } from "@/lib/tripDateOptions";

export type OcrExpenseDraft = {
  readonly title: string;
  readonly totalAmount: number | null;
  readonly currency: string;
  readonly fxRate: number;
  readonly expenseDate: string;
  readonly memo: string;
};

type ExpenseFormModalProps = {
  readonly trip: Trip;
  readonly members: readonly TripMember[];
  readonly ocrDraft: OcrExpenseDraft;
  readonly modalTab: "standard" | "ocr" | "deposit";
  readonly onModalTabChange: (tab: "standard" | "ocr" | "deposit") => void;
  readonly onClose: () => void;
  readonly schedules: readonly ScheduleItem[];
  readonly treasurerId: string;
};

const PAYMENT_TYPES = ["individual-card", "individual-cash", "shared-card", "shared-cash"] as const;
type PaymentType = (typeof PAYMENT_TYPES)[number];

type PaymentParts = {
  readonly payerType: "shared" | "individual";
  readonly payMethod: "card" | "cash";
};

function readPaymentType(value: string): PaymentType {
  switch (value) {
    case "individual-card":
    case "individual-cash":
    case "shared-card":
    case "shared-cash":
      return value;
    default:
      return "individual-card";
  }
}

function assertNever(value: never): never {
  throw new Error(`Unhandled payment type: ${value}`);
}

function unpackPaymentType(paymentType: PaymentType): PaymentParts {
  switch (paymentType) {
    case "individual-card":
      return { payerType: "individual", payMethod: "card" };
    case "individual-cash":
      return { payerType: "individual", payMethod: "cash" };
    case "shared-card":
      return { payerType: "shared", payMethod: "card" };
    case "shared-cash":
      return { payerType: "shared", payMethod: "cash" };
    default:
      return assertNever(paymentType);
  }
}

const compactFieldStyle = {
  padding: "12px",
  borderRadius: "12px",
  border: "1px solid var(--border)",
  width: "100%",
  height: "46px",
  backgroundColor: "var(--surface)",
  fontSize: "14px"
} as const;

export function ExpenseFormModal({ 
  trip, 
  members, 
  ocrDraft, 
  modalTab, 
  onModalTabChange, 
  onClose,
  schedules,
  treasurerId
}: ExpenseFormModalProps) {
  // Real-time exchange rate state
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
        console.error("모달 실시간 환율 API 호출 실패:", err);
      }
    }
    fetchRates();
  }, [trip.baseCurrency]);

  // Standard Form states
  const [selectedScheduleId, setSelectedScheduleId] = useState("");
  const [titleText, setTitleText] = useState("");
  const [amountInput, setAmountInput] = useState<number | "">("");
  const [currency, setCurrency] = useState(trip.baseCurrency === "KRW" && trip.title.includes("Tokyo") ? "JPY" : trip.baseCurrency);
  const expenseDateOptions = useMemo(() => buildTripExpenseDateOptions(trip.startDate, trip.endDate), [trip.startDate, trip.endDate]);
  const [selectedExpenseDateOptionId, setSelectedExpenseDateOptionId] = useState(getTripExpenseDateOptionId(trip.startDate));
  const [isDateReadOnly, setIsDateReadOnly] = useState(false);
  const [paymentType, setPaymentType] = useState<PaymentType>("individual-card");
  const [noteText, setNoteText] = useState("");

  // OCR Form states
  const [ocrPaymentType, setOcrPaymentType] = useState<PaymentType>("individual-card");

  // Shared Budget Deposit (회비 입금) Form states
  const [depositAmount, setDepositAmount] = useState<number | "">("");
  const [depositPaidBy, setDepositPaidBy] = useState(members[0]?.id || "u-owner");
  const [selectedDepositDateOptionId, setSelectedDepositDateOptionId] = useState(getTripExpenseDateOptionId(trip.startDate));
  const [depositMemo, setDepositMemo] = useState("회비 납부");

  const [isSubmitting, setIsSubmitting] = useState(false);

  async function handleSubmit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (isSubmitting) return;
    setIsSubmitting(true);

    const formData = new FormData(e.currentTarget);
    try {
      await createEqualExpenseAction(formData);
      onClose();
    } catch (err) {
      console.error("경비 등록 실패:", err);
      alert("경비 등록 도중 오류가 발생했습니다.");
    } finally {
      setIsSubmitting(false);
    }
  }

  // Authentication & Treasurer filtering
  const currentUser = members[0] || { id: "u-owner", name: "여행자" };
  const hasTreasurer = treasurerId !== "";
  const isUserTreasurer = !hasTreasurer || treasurerId === currentUser.id;

  // Auto pre-fill title and date when standard itinerary schedule changes
  function handleScheduleChange(scheduleId: string) {
    setSelectedScheduleId(scheduleId);
    if (!scheduleId) {
      setTitleText("");
      setSelectedExpenseDateOptionId(getTripExpenseDateOptionId(trip.startDate));
      setIsDateReadOnly(false);
    } else {
      const sch = schedules.find((s) => s.id === scheduleId);
      if (sch) {
        setTitleText(sch.title);
        if (sch.startAt) {
          const scheduleDate = sch.startAt.split("T")[0] ?? trip.startDate;
          setSelectedExpenseDateOptionId(getTripExpenseDateOptionIdForDate(scheduleDate, trip.startDate, trip.endDate));
          setIsDateReadOnly(true);
        } else {
          setSelectedExpenseDateOptionId(getTripExpenseDateOptionId(trip.startDate));
          setIsDateReadOnly(false);
        }
      }
    }
  }

  // Calculate dynamic FX rate based on API rates
  let calculatedFxRate = 1;
  if (currency !== trip.baseCurrency) {
    if (rates && rates[currency]) {
      calculatedFxRate = 1 / rates[currency];
    } else {
      // Fallbacks if API fails
      if (currency === "JPY") calculatedFxRate = 9.1;
      else if (currency === "USD") calculatedFxRate = 1350;
      else if (currency === "EUR") calculatedFxRate = 1450;
    }
  }

  // Pack memo strings
  const expenseDate = resolveTripExpenseDateOptionDate(expenseDateOptions, selectedExpenseDateOptionId, trip.startDate);
  const depositDate = resolveTripExpenseDateOptionDate(expenseDateOptions, selectedDepositDateOptionId, trip.startDate);
  const paymentParts = unpackPaymentType(paymentType);
  const packedMemo = JSON.stringify({
    note: noteText,
    payerType: paymentParts.payerType,
    payMethod: paymentParts.payMethod,
    isDeposit: false
  });

  const ocrPaymentParts = unpackPaymentType(ocrPaymentType);
  const packedOcrMemo = JSON.stringify({
    note: ocrDraft.memo || "",
    payerType: ocrPaymentParts.payerType,
    payMethod: ocrPaymentParts.payMethod,
    isDeposit: false
  });

  const packedDepositMemo = JSON.stringify({
    note: depositMemo,
    payerType: "shared",
    payMethod: "cash",
    isDeposit: true
  });

  return (
    <div style={{
      position: "fixed",
      inset: 0,
      backgroundColor: "rgba(0, 0, 0, 0.4)",
      backdropFilter: "blur(6px)",
      zIndex: 2000,
      display: "flex",
      alignItems: "flex-end",
      justifyContent: "center"
    }} onClick={onClose}>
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
        onClick={(event) => event.stopPropagation()}
      >
        {/* Header */}
        <div className="flex justify-between items-center mb-4" style={{ borderBottom: "1px solid var(--border)", paddingBottom: "12px" }}>
          <div style={{ display: "flex", alignItems: "center", gap: "8px" }}>
            <h2 style={{ fontSize: "18px", fontWeight: 900 }}>새 내역 등록</h2>
          </div>
          <button onClick={onClose} style={{ fontSize: "20px", color: "var(--muted)" }}>
            <i className="fa-solid fa-xmark"></i>
          </button>
        </div>

        {/* Tab switcher supporting Standard, OCR, and Deposit */}
        <div style={{
          display: "grid",
          gridTemplateColumns: "1fr 1fr 1fr",
          backgroundColor: "var(--surface)",
          padding: "4px",
          borderRadius: "14px",
          border: "1px solid var(--border)",
          marginBottom: "20px"
        }}>
          <button 
            type="button"
            onClick={() => onModalTabChange("standard")} 
            style={{ 
              padding: "10px 4px", 
              fontSize: "12px", 
              fontWeight: 700, 
              borderRadius: "10px",
              backgroundColor: modalTab === "standard" ? "var(--secondary-subtle)" : "transparent",
              color: modalTab === "standard" ? "var(--secondary)" : "var(--muted)",
              textAlign: "center"
            }}
          >
            일반 지출
          </button>
          <button 
            type="button"
            onClick={() => onModalTabChange("ocr")} 
            style={{ 
              padding: "10px 4px", 
              fontSize: "12px", 
              fontWeight: 700, 
              borderRadius: "10px",
              backgroundColor: modalTab === "ocr" ? "var(--secondary-subtle)" : "transparent",
              color: modalTab === "ocr" ? "var(--secondary)" : "var(--muted)",
              textAlign: "center"
            }}
          >
            영수증 OCR
          </button>
          <button 
            type="button"
            onClick={() => onModalTabChange("deposit")} 
            style={{ 
              padding: "10px 4px", 
              fontSize: "12px", 
              fontWeight: 700, 
              borderRadius: "10px",
              backgroundColor: modalTab === "deposit" ? "var(--accent-subtle)" : "transparent",
              color: modalTab === "deposit" ? "var(--accent)" : "var(--muted)",
              textAlign: "center"
            }}
          >
            회비 충전
          </button>
        </div>

        {/* Tab Contents */}
        {modalTab === "standard" ? (
          <form className="stacked-form" onSubmit={handleSubmit}>
            <input name="tripId" type="hidden" value={trip.id} />
            <input name="settlementStatus" type="hidden" value="unsplit" />
            <input name="fxRate" type="hidden" value={calculatedFxRate} />
            <input name="memo" type="hidden" value={packedMemo} />
            <input name="expenseDate" type="hidden" value={expenseDate} />

            {/* Itinerary Schedule linkage */}
            <div className="input-group">
              <label>연동할 일정 장소 (선택)</label>
              <select
                value={selectedScheduleId}
                onChange={(e) => handleScheduleChange(e.target.value)}
                style={{ padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%", height: "46px", backgroundColor: "var(--surface)" }}
              >
                <option value="">일정에 없는 지출 (공동 경비)</option>
                {schedules.map((s) => (
                  <option key={s.id} value={s.id}>
                    {s.title} ({s.startAt ? (s.startAt.split("T")[0]?.slice(5) ?? "날짜 없음") : "날짜 없음"})
                  </option>
                ))}
              </select>
            </div>

            <div className="input-group">
              <label>지출 내용 (경비 제목)</label>
              <input 
                name="title" 
                type="text" 
                placeholder="예: 택시비, 마트 쇼핑" 
                value={titleText}
                onChange={(e) => !isDateReadOnly && setTitleText(e.target.value)}
                readOnly={isDateReadOnly}
                style={{ 
                  padding: "12px", 
                  borderRadius: "12px", 
                  border: "1px solid var(--border)", 
                  width: "100%", 
                  backgroundColor: isDateReadOnly ? "var(--border)" : "var(--bg)",
                  color: isDateReadOnly ? "var(--muted)" : "var(--fg)"
                }}
                required 
              />
            </div>

            <div className="input-group" style={{ display: "grid", gridTemplateColumns: "2fr 1fr", gap: "12px" }}>
              <div>
                <label>지출 금액</label>
                <input 
                  name="totalAmount" 
                  type="number" 
                  placeholder="예: 4200" 
                  value={amountInput}
                  onChange={(e) => setAmountInput(e.target.value !== "" ? Number(e.target.value) : "")}
                  style={{ padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%" }}
                  required 
                />
              </div>
              <div>
                <label>통화 종류</label>
                <input 
                  name="currency" 
                  type="text" 
                  value={currency} 
                  onChange={(e) => setCurrency(e.target.value.toUpperCase())}
                  maxLength={3} 
                  style={{ padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%", textAlign: "center", textTransform: "uppercase" }}
                  required 
                />
              </div>
            </div>

            <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: "12px", marginBottom: "16px" }}>
              <div>
                <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "6px" }}>결제자</label>
                <select
                  name="paidBy"
                  style={compactFieldStyle}
                >
                  {members.map((m) => (
                    <option key={m.id} value={m.id}>{m.name}</option>
                  ))}
                </select>
              </div>
              <div>
                <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "6px" }}>결제 일자</label>
                <select
                  value={selectedExpenseDateOptionId}
                  onChange={(event) => setSelectedExpenseDateOptionId(event.target.value)}
                  disabled={isDateReadOnly}
                  style={{
                    ...compactFieldStyle,
                    backgroundColor: isDateReadOnly ? "var(--border)" : "var(--surface)",
                    color: isDateReadOnly ? "var(--muted)" : "var(--fg)"
                  }}
                  required
                >
                  {expenseDateOptions.map((option) => (
                    <option key={option.id} value={option.id}>{option.label}</option>
                  ))}
                </select>
              </div>
            </div>

            {/* Payment type selector - hidden/filtered if Treasurer exists and user is not Treasurer */}
            <div className="input-group">
              <label>결제 방식 및 수단</label>
              <select
                value={paymentType}
                onChange={(e) => setPaymentType(readPaymentType(e.target.value))}
                style={compactFieldStyle}
              >
                <option value="individual-card">개인돈 - 카드</option>
                <option value="individual-cash">개인돈 - 현금</option>
                {isUserTreasurer && (
                  <>
                    <option value="shared-card">공금 - 카드</option>
                    <option value="shared-cash">공금 - 현금</option>
                  </>
                )}
              </select>
            </div>

            <div className="input-group">
              <label>메모</label>
              <textarea 
                placeholder="지출처, 영수증 번호 등 메모..." 
                value={noteText}
                onChange={(e) => setNoteText(e.target.value)}
                style={{ minHeight: "80px", padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%" }} 
              />
            </div>

            {selectedScheduleId && <input type="hidden" name="scheduleId" value={selectedScheduleId} />}

            <button className="btn-primary" type="submit" disabled={isSubmitting} style={{ width: "100%", height: "50px", borderRadius: "12px", fontSize: "15px", fontWeight: 800, background: "var(--secondary)" }}>
              {isSubmitting ? "등록 중..." : "경비 등록 완료"}
            </button>
          </form>
        ) : modalTab === "ocr" ? (
          <div>
            <p className="text-xs text-muted mb-4" style={{ lineHeight: "1.4" }}>
              카메라로 찍은 영수증 분석 결과를 바탕으로 빠르게 지출을 자동 등록할 수 있습니다.
            </p>
            
            <div style={{
              background: "var(--surface)",
              border: "1.5px dashed var(--border)",
              borderRadius: "18px",
              padding: "20px",
              marginBottom: "20px",
              position: "relative",
              boxShadow: "var(--shadow-sm)"
            }}>
              <div style={{
                position: "absolute",
                top: "-1px",
                left: "10%",
                right: "10%",
                height: "4px",
                background: "repeating-linear-gradient(90deg, transparent, transparent 4px, var(--bg) 4px, var(--bg) 8px)"
              }}></div>
              
              <h3 style={{ fontSize: "13px", color: "var(--secondary)", fontWeight: 800, marginBottom: "14px", textTransform: "uppercase", letterSpacing: "0.05em", textAlign: "center" }}>
                추출된 영수증 내역 초안
              </h3>
              
              <div style={{ display: "grid", gap: "10px", fontSize: "13px" }}>
                <div style={{ display: "flex", justifyContent: "space-between", borderBottom: "1px dashed var(--border)", paddingBottom: "8px" }}>
                  <span style={{ color: "var(--muted)" }}>가맹점 상호</span>
                  <span className="font-bold" style={{ color: "var(--fg)" }}>{ocrDraft.title}</span>
                </div>
                <div style={{ display: "flex", justifyContent: "space-between", borderBottom: "1px dashed var(--border)", paddingBottom: "8px" }}>
                  <span style={{ color: "var(--muted)" }}>결제 일자</span>
                  <span className="font-bold" style={{ color: "var(--fg)" }}>{ocrDraft.expenseDate}</span>
                </div>
                <div style={{ display: "flex", justifyContent: "space-between", paddingTop: "4px" }}>
                  <span style={{ color: "var(--muted)", fontWeight: "bold" }}>총 금액</span>
                  <span className="font-bold" style={{ color: "var(--secondary)", fontSize: "15px" }}>
                    {ocrDraft.totalAmount?.toLocaleString() ?? "확인 필요"} {ocrDraft.currency}
                  </span>
                </div>
              </div>
            </div>

            <form className="stacked-form" onSubmit={handleSubmit}>
              <input name="tripId" type="hidden" value={trip.id} />
              <input name="title" type="hidden" value={ocrDraft.title} />
              <input name="totalAmount" type="hidden" value={ocrDraft.totalAmount ?? 0} />
              <input name="currency" type="hidden" value={ocrDraft.currency} />
              <input name="fxRate" type="hidden" value={ocrDraft.fxRate} />
              <input name="expenseDate" type="hidden" value={ocrDraft.expenseDate} />
              
              {/* OCR Payment category selector */}
              <div className="input-group">
                <label>결제 방식 및 수단</label>
                <select
                  value={ocrPaymentType}
                  onChange={(e) => setOcrPaymentType(readPaymentType(e.target.value))}
                  style={compactFieldStyle}
                >
                  <option value="individual-card">개인돈 - 카드</option>
                  <option value="individual-cash">개인돈 - 현금</option>
                  {isUserTreasurer && (
                    <>
                      <option value="shared-card">공금 - 카드</option>
                      <option value="shared-cash">공금 - 현금</option>
                    </>
                  )}
                </select>
              </div>

              <input type="hidden" name="memo" value={packedOcrMemo} />
              <input name="settlementStatus" type="hidden" value="unsplit" />

              <button className="btn-primary" type="submit" disabled={isSubmitting} style={{ width: "100%", height: "50px", borderRadius: "12px", fontSize: "15px", fontWeight: 800, background: "var(--secondary)" }}>
                {isSubmitting ? "등록 중..." : "OCR 초안으로 경비 등록"}
              </button>
            </form>
          </div>
        ) : (
          /* DEPOSIT TAB: 충전/회비 입금 처리 */
          <form className="stacked-form" onSubmit={handleSubmit}>
            <input name="tripId" type="hidden" value={trip.id} />
            <input name="title" type="hidden" value="공금 회비 충전" />
            <input name="currency" type="hidden" value={trip.baseCurrency} />
            <input name="fxRate" type="hidden" value="1" />
            <input name="settlementStatus" type="hidden" value="settled" />
            <input name="memo" type="hidden" value={packedDepositMemo} />
            <input name="expenseDate" type="hidden" value={depositDate} />

            <p className="text-xs text-muted mb-4" style={{ lineHeight: "1.4" }}>
              여행 중 함께 걷어서 사용할 공금(회비) 납부 내역을 등록합니다. 등록된 충전액은 공금 예산 한도로 즉시 반영됩니다.
            </p>

            <div className="input-group">
              <label>납부 금액 ({trip.baseCurrency})</label>
              <input 
                name="totalAmount"
                type="number"
                placeholder="예: 50000"
                value={depositAmount}
                onChange={(e) => setDepositAmount(e.target.value !== "" ? Number(e.target.value) : "")}
                style={{ padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%" }}
                required 
              />
            </div>

            <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: "12px", marginBottom: "16px" }}>
              <div>
                <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "6px" }}>납부한 멤버</label>
                <select
                  name="paidBy"
                  value={depositPaidBy}
                  onChange={(e) => setDepositPaidBy(e.target.value)}
                  style={compactFieldStyle}
                >
                  {members.map((m) => (
                    <option key={m.id} value={m.id}>{m.name}</option>
                  ))}
                </select>
              </div>
              <div>
                <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "6px" }}>납부 일자</label>
                <select
                  value={selectedDepositDateOptionId}
                  onChange={(event) => setSelectedDepositDateOptionId(event.target.value)}
                  style={compactFieldStyle}
                  required
                >
                  {expenseDateOptions.map((option) => (
                    <option key={option.id} value={option.id}>{option.label}</option>
                  ))}
                </select>
              </div>
            </div>

            <div className="input-group">
              <label>내역 메모</label>
              <input
                type="text"
                value={depositMemo}
                onChange={(e) => setDepositMemo(e.target.value)}
                style={{ padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%", backgroundColor: "var(--bg)" }}
                required
              />
            </div>

            <button className="btn-primary" type="submit" disabled={isSubmitting} style={{ width: "100%", height: "50px", borderRadius: "12px", fontSize: "15px", fontWeight: 800, background: "var(--accent)" }}>
              {isSubmitting ? "등록 중..." : "회비 충전 등록 완료"}
            </button>
          </form>
        )}
      </div>
    </div>
  );
}
