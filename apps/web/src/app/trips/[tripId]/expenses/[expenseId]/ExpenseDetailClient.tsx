"use client";

import { useState, useEffect } from "react";
import Link from "next/link";
import { updateExpenseSplitAction } from "@/app/actions";
import type { Trip, Expense, TripMember } from "@/lib/types";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";
import { TripNav } from "@/components/TripNav";
import { CustomSelect } from "@/components/CustomSelect";

function currencySymbol(currency: string): string {
  return currency === "JPY" ? "¥" : currency === "USD" ? "$" : "₩";
}

type ExpenseDetailClientProps = {
  readonly trip: Trip;
  readonly expense: Expense;
  readonly members: readonly TripMember[];
};

type ItemInput = {
  id: string;
  name: string;
  amount: number;
  participantIds: string[];
};

export function ExpenseDetailClient({ trip, expense, members }: ExpenseDetailClientProps) {

  const [currentUserId, setCurrentUserId] = useState<string | null>(null);
  const [rates, setRates] = useState<Record<string, number> | null>(null);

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

  useEffect(() => {
    async function fetchExchangeRates() {
      try {
        const res = await fetch(`https://open.er-api.com/v6/latest/${trip.baseCurrency}`);
        if (res.ok) {
          const data = await res.json();
          if (data && data.rates) {
            setRates(data.rates);
          }
        }
      } catch (err) {
        console.error("정산 방식 지정 실시간 환율 API 호출 실패:", err);
      }
    }
    fetchExchangeRates();
  }, []);

  const isUserTreasurer = currentUserId ? members.some((m) => m.id === currentUserId && m.role === "owner") : false;

  const currentUser = (currentUserId ? members.find(m => m.id === currentUserId) : null)
    ?? members[0]
    ?? { id: "u-owner", name: "여행자" };
  // currentUserId 로드 전엔 true(낙관적) — 로드 후 실제 결제자 여부로 확정
  const isPayer = currentUserId !== null
    ? expense.paidBy === currentUserId
    : true;

  // Split Type State
  const [splitType, setSplitType] = useState<"equal" | "item">(
    (expense.splitType as "equal" | "item") || "equal"
  );

  const [payerType, setPayerType] = useState<"individual" | "shared">(expense.payerType || "individual");
  const [usageType, setUsageType] = useState<"shared" | "individual">(expense.usageType || "shared");
  const [noteText, setNoteText] = useState(() => {
    const m = expense.memo || "";
    try {
      const p = JSON.parse(m);
      if (p && typeof p === "object") {
        return String(p.memo ?? p.note ?? "");
      }
    } catch {}
    return m;
  });

  const packedMemo = JSON.stringify({
    note: noteText,
    payerType,
    usageType,
    payMethod: "card",
    isDeposit: false
  });

  let currentFxRate = expense.fxRate;
  if (rates) {
    const rate = rates[expense.currency];
    if (rate) {
      currentFxRate = 1 / rate;
    }
  }
  const currentAmountBase = expense.currency === trip.baseCurrency
    ? expense.totalAmount
    : Math.round(expense.totalAmount * currentFxRate);

  // EQUAL split state (Which members participate in the N-split)
  const [equalParticipants, setEqualParticipants] = useState<string[]>(
    expense.usageType === "individual"
      ? [expense.paidBy]
      : expense.participants.map((p) => p.userId)
  );

  // ITEMIZED split state (Sub-items and member tags)
  const [items, setItems] = useState<ItemInput[]>([
    {
      id: "item-1",
      name: "세부 항목 1",
      amount: expense.totalAmount,
      participantIds: members.map((m) => m.id)
    }
  ]);

  // Load existing items if any or initialize
  useEffect(() => {
    // If expense has splitType 'item', item rows can be pre-filled from participants.
    // Persisted item rows are not part of the current expense payload, so edits start from total amount.
    if (expense.splitType === "item") {
      setItems([
        {
          id: "item-1",
          name: "메인 메뉴 분할",
          amount: Math.round(expense.totalAmount * 0.7),
          participantIds: members.slice(0, Math.max(1, members.length - 1)).map((m) => m.id)
        },
        {
          id: "item-2",
          name: "추가 음료 분할",
          amount: expense.totalAmount - Math.round(expense.totalAmount * 0.7),
          participantIds: members.map((m) => m.id)
        }
      ]);
    }
  }, [expense, members]);

  // Helper: toggle member in Equal Split list
  function handleToggleEqualParticipant(userId: string) {
    if (!isPayer) return;
    if (equalParticipants.includes(userId)) {
      if (equalParticipants.length === 1) {
        alert("최소 1명 이상의 정산 참여자가 필요합니다.");
        return;
      }
      setEqualParticipants(equalParticipants.filter((id) => id !== userId));
    } else {
      setEqualParticipants([...equalParticipants, userId]);
    }
  }

  // Helpers for Itemized Split
  function handleAddItem() {
    const newId = `item-${Date.now()}`;
    setItems([
      ...items,
      {
        id: newId,
        name: `새 세부 항목 ${items.length + 1}`,
        amount: 0,
        participantIds: members.map((m) => m.id)
      }
    ]);
  }

  function handleRemoveItem(id: string) {
    if (items.length === 1) {
      alert("최소 1개 이상의 지출 항목이 필요합니다.");
      return;
    }
    setItems(items.filter((item) => item.id !== id));
  }

  function handleUpdateItemField(id: string, field: "name" | "amount", value: string | number) {
    setItems(
      items.map((item) => {
        if (item.id !== id) return item;
        return {
          ...item,
          [field]: field === "amount" ? Number(value) : value
        };
      })
    );
  }

  function handleToggleItemParticipant(itemId: string, userId: string) {
    setItems(
      items.map((item) => {
        if (item.id !== itemId) return item;
        const currentIds = item.participantIds;
        const newIds = currentIds.includes(userId)
          ? currentIds.filter((id) => id !== userId)
          : [...currentIds, userId];
        
        if (newIds.length === 0) {
          alert("각 항목은 최소 1명 이상의 참여 멤버가 지정되어야 합니다.");
          return item;
        }
        return { ...item, participantIds: newIds };
      })
    );
  }

  // CALCULATING SUMS AND ALLOCATIONS
  
  // 1. Equal Split calculation
  const equalAmountPerPerson = equalParticipants.length > 0 
    ? expense.totalAmount / equalParticipants.length 
    : 0;

  // 2. Itemized Split calculation
  const totalItemizedAmount = items.reduce((sum, item) => sum + item.amount, 0);
  const isSumMatched = Math.abs(totalItemizedAmount - expense.totalAmount) < 0.01;

  // Map user ID to total share amount based on splitType selection
  const calculatedShares: Record<string, number> = {};
  
  // Initialize
  members.forEach((m) => {
    calculatedShares[m.id] = 0;
  });

  if (usageType === "individual") {
    calculatedShares[expense.paidBy] = expense.totalAmount;
  } else if (splitType === "equal") {
    equalParticipants.forEach((userId) => {
      calculatedShares[userId] = equalAmountPerPerson;
    });
  } else {
    // Distribute itemized shares
    items.forEach((item) => {
      if (item.participantIds.length > 0) {
        const share = item.amount / item.participantIds.length;
        item.participantIds.forEach((userId) => {
          if (calculatedShares[userId] !== undefined) {
            calculatedShares[userId] += share;
          }
        });
      }
    });
  }

  // Convert calculated shares to base currency (KRW) for DB storage
  const participantsList = Object.entries(calculatedShares).map(([userId, amount]) => {
    const amountBase = Math.round(amount * currentFxRate);
    return {
      userId,
      amount: amountBase
    };
  }).filter((p) => p.amount > 0);

  // Prepare standard serialized payload for server submission
  const participantsJson = JSON.stringify(participantsList);
  const itemsJson = JSON.stringify(
    items.map((it) => ({
      name: it.name,
      amount: Math.round(it.amount * currentFxRate),
      participantIds: it.participantIds
    }))
  );

  async function handleMissingSupabaseSubmit(e: React.FormEvent) {
    const supabase = createSupabaseBrowserClient();
    if (supabase === null) {
      e.preventDefault();
      alert("Supabase 설정이 없어 지출 정산을 저장할 수 없습니다.");
    }
  }

  const getCleanMemo = (memoStr: string | null) => {
    if (!memoStr) return "";
    try {
      const parsed = JSON.parse(memoStr);
      if (parsed && typeof parsed === "object") {
        return parsed.memo ?? parsed.note ?? "";
      }
    } catch (e) {
      // ignore
    }
    return memoStr;
  };

  return (
    <div style={{ paddingBottom: "120px" }}>
      <header className="page-header glass">
        <Link href={`/trips/${trip.id}/expenses`}>
          <span>&larr;</span>
        </Link>
        <h2 style={{ fontSize: "18px", marginLeft: "16px" }}>정산 방식 지정</h2>
      </header>

      {/* Expense info summary card */}
      <div className="card" style={{ margin: "16px 24px", padding: "20px" }}>
        <p className="text-xs text-muted" style={{ fontWeight: 700, marginBottom: "4px" }}>경비 요약</p>
        <h3 style={{ fontSize: "20px", marginBottom: "8px" }}>{expense.title}</h3>
        
        <div className="flex justify-between items-center" style={{ marginTop: "12px" }}>
          <div>
            <span className="font-bold" style={{ fontSize: "22px", fontFamily: "var(--font-mono)" }}>
              {currencySymbol(expense.currency)} {expense.totalAmount.toLocaleString()}
            </span>
            <span className="text-xs text-muted" style={{ marginLeft: "8px" }}>
              (환율: {currentFxRate.toFixed(2)})
            </span>
          </div>
          <div className="amount-krw" style={{ fontSize: "13px", fontWeight: 700 }}>
            ≈ {currencySymbol(trip.baseCurrency)} {currentAmountBase.toLocaleString()}
          </div>
        </div>

        <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: "8px", marginTop: "16px", paddingTop: "12px", borderTop: "1px solid var(--border)" }}>
          <div className="text-xs text-muted">
            결제자: <strong>{members.find((m) => m.id === expense.paidBy)?.name || "지정되지 않음"}</strong>
          </div>
          <div className="text-xs text-muted text-right">
            일자: <strong>{expense.expenseDate}</strong>
          </div>
        </div>

        <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: "8px", marginTop: "8px", fontSize: "12px", color: "var(--muted)" }}>
          <div>
            결제 구분: <strong>{expense.payerType === "shared" ? "공금" : "개인돈"}</strong>
          </div>
          <div className="text-right">
            지출 용도: <strong>{expense.usageType === "individual" ? "개인 용도" : "공동 용도"}</strong>
          </div>
        </div>

        {expense.memo && getCleanMemo(expense.memo) && (
          <div style={{ marginTop: "12px", padding: "10px 14px", backgroundColor: "var(--bg)", borderRadius: "10px", fontSize: "12px", color: "var(--fg)", borderLeft: "3px solid var(--accent)" }}>
            메모: {getCleanMemo(expense.memo)}
          </div>
        )}
      </div>

      {/* Editor Warning if not the payer */}
      {!isPayer && (
        <div className="card" style={{ margin: "0 24px 16px", padding: "12px", backgroundColor: "var(--secondary-subtle)", borderColor: "var(--secondary)", color: "var(--secondary)", fontSize: "13px", fontWeight: 600 }}>
          [안내] 이 경비의 등록자({members.find((m) => m.id === expense.paidBy)?.name})만 분할 방식을 변경할 수 있으며, 현재는 조회만 가능합니다.
        </div>
      )}

      {/* Split strategy tab selectors & Split logic configurations & Summary calculation results */}
      {usageType !== "individual" ? (
        <>
          <div className="tab-container" style={{ margin: "0 24px 20px" }}>
            <button
              className={`tab-btn ${splitType === "equal" ? "active" : ""}`}
              onClick={() => isPayer && setSplitType("equal")}
              disabled={!isPayer}
              style={{ cursor: isPayer ? "pointer" : "default" }}
            >
              N빵 균등 분할
            </button>
            <button
              className={`tab-btn ${splitType === "item" ? "active" : ""}`}
              onClick={() => isPayer && setSplitType("item")}
              disabled={!isPayer}
              style={{ cursor: isPayer ? "pointer" : "default" }}
            >
              항목별 분할
            </button>
          </div>

          <div style={{ padding: "0 24px" }}>
            {splitType === "equal" ? (
              /* EQUAL SPLIT UI */
              <div className="card" style={{ padding: "20px" }}>
                <h4 style={{ fontSize: "15px", marginBottom: "16px" }}>함께 정산할 멤버 선택</h4>
                <div style={{ display: "grid", gap: "12px" }}>
                  {members.map((member) => {
                    const isSelected = equalParticipants.includes(member.id);
                    return (
                      <div
                        key={member.id}
                        onClick={() => handleToggleEqualParticipant(member.id)}
                        className="flex justify-between items-center"
                        style={{
                          padding: "12px 16px",
                          borderRadius: "12px",
                          border: "1px solid var(--border)",
                          backgroundColor: isSelected ? "var(--accent-subtle)" : "var(--surface)",
                          borderColor: isSelected ? "var(--accent)" : "var(--border)",
                          cursor: isPayer ? "pointer" : "default"
                        }}
                      >
                        <span className="font-bold" style={{ color: isSelected ? "var(--accent)" : "inherit" }}>
                          {member.name} {member.id === currentUser.id ? "(나)" : ""}
                        </span>
                        <div style={{ display: "flex", alignItems: "center", gap: "12px" }}>
                          {isSelected ? (
                            <>
                              <span className="text-xs font-bold text-accent" style={{ fontFamily: "var(--font-mono)", display: "flex", flexDirection: "column", alignItems: "flex-end" }}>
                                <span>
                                  {currencySymbol(expense.currency)} {Math.round(equalAmountPerPerson).toLocaleString()}
                                </span>
                                {expense.currency !== trip.baseCurrency && (
                                  <span style={{ fontSize: "10px", color: "var(--muted)", fontWeight: "normal", marginTop: "2px" }}>
                                    (≈ {currencySymbol(trip.baseCurrency)} {Math.round(equalAmountPerPerson * currentFxRate).toLocaleString()})
                                  </span>
                                )}
                              </span>
                              <input
                                type="checkbox"
                                checked={true}
                                readOnly
                                style={{
                                  accentColor: "var(--accent)",
                                  width: "18px",
                                  height: "18px",
                                  cursor: isPayer ? "pointer" : "default"
                                }}
                              />
                            </>
                          ) : (
                            <input
                              type="checkbox"
                              checked={false}
                              readOnly
                              style={{
                                width: "18px",
                                height: "18px",
                                cursor: isPayer ? "pointer" : "default"
                              }}
                            />
                          )}
                        </div>
                      </div>
                    );
                  })}
                </div>
              </div>
            ) : (
              /* ITEMIZED SPLIT UI */
              <div>
                <div className="flex justify-between items-center mb-4">
                  <h4 style={{ fontSize: "15px" }}>세부 지출 항목 지정</h4>
                  {isPayer && (
                    <button
                      type="button"
                      onClick={handleAddItem}
                      className="text-accent font-bold"
                      style={{ fontSize: "13px", display: "flex", alignItems: "center", gap: "4px" }}
                    >
                      + 항목 추가
                    </button>
                  )}
                </div>

                <div style={{ display: "grid", gap: "16px" }}>
                  {items.map((item, idx) => (
                    <div key={item.id} className="card" style={{ padding: "16px", position: "relative" }}>
                      {isPayer && (
                        <button
                          type="button"
                          onClick={() => handleRemoveItem(item.id)}
                          style={{ 
                            position: "absolute", 
                            top: "12px", 
                            right: "12px", 
                            color: "var(--danger)", 
                            opacity: 0.8, 
                            padding: "6px"
                          }}
                          title="항목 삭제"
                        >
                          <i className="fa-regular fa-trash-can" style={{ fontSize: "16px" }}></i>
                        </button>
                      )}

                      <div className="input-group" style={{ marginBottom: "12px", width: "90%" }}>
                        <label style={{ fontSize: "11px" }}>항목 이름</label>
                        <input
                          type="text"
                          value={item.name}
                          onChange={(e) => handleUpdateItemField(item.id, "name", e.target.value)}
                          disabled={!isPayer}
                          style={{ padding: "8px 12px", fontSize: "14px" }}
                        />
                      </div>

                      <div className="input-group" style={{ marginBottom: "16px" }}>
                        <label style={{ fontSize: "11px" }}>금액 ({expense.currency === "JPY" ? "¥" : "원"})</label>
                        <input
                          type="number"
                          value={item.amount || ""}
                          onChange={(e) => handleUpdateItemField(item.id, "amount", e.target.value)}
                          disabled={!isPayer}
                          placeholder="0"
                          style={{ padding: "8px 12px", fontSize: "14px", fontFamily: "var(--font-mono)" }}
                        />
                      </div>

                      <div>
                        <label className="text-xs text-muted mb-2 font-bold" style={{ display: "block" }}>이 항목을 같이 쓴 사람</label>
                        <div style={{ display: "flex", gap: "6px", flexWrap: "wrap" }}>
                          {members.map((member) => {
                            const isSelected = item.participantIds.includes(member.id);
                            return (
                              <button
                                key={member.id}
                                type="button"
                                onClick={() => handleToggleItemParticipant(item.id, member.id)}
                                disabled={!isPayer}
                                className={`action-tag`}
                                style={{
                                  padding: "6px 12px",
                                  backgroundColor: isSelected ? "var(--accent-subtle)" : "var(--bg)",
                                  borderColor: isSelected ? "var(--accent)" : "var(--border)",
                                  borderWidth: "1px",
                                  borderStyle: "solid",
                                  color: isSelected ? "var(--accent)" : "var(--muted)",
                                  fontWeight: isSelected ? 700 : "normal",
                                  borderRadius: "8px",
                                  fontSize: "12px"
                                }}
                              >
                                {member.name}
                              </button>
                            );
                          })}
                        </div>
                      </div>
                    </div>
                  ))}
                </div>

                {/* Sum validation indicator */}
                <div
                  className="card"
                  style={{
                    padding: "14px",
                    textAlign: "center",
                    backgroundColor: isSumMatched ? "var(--secondary-subtle)" : "#fef2f2",
                    color: isSumMatched ? "var(--secondary)" : "var(--danger)",
                    borderColor: isSumMatched ? "var(--secondary)" : "#fca5a5",
                    fontSize: "13px",
                    fontWeight: 700,
                    marginTop: "16px"
                  }}
                >
                  {isSumMatched ? (
                    <span>
                      ✓ 항목 총금액과 지출 총액이 일치합니다!
                    </span>
                  ) : (
                    <span>
                      ⚠️ 항목 금액 합계(
                      {currencySymbol(expense.currency)}{totalItemizedAmount.toLocaleString()}
                      )가 총액(
                      {currencySymbol(expense.currency)}{expense.totalAmount.toLocaleString()}
                      )과 일치해야 합니다. (차액: {expense.totalAmount - totalItemizedAmount})
                    </span>
                  )}
                </div>
              </div>
            )}
          </div>

          {/* Summary calculation results */}
          <div className="card" style={{ margin: "20px 24px", padding: "20px", borderTop: "2px solid var(--accent)" }}>
            <h4 style={{ fontSize: "15px", marginBottom: "12px" }}>최종 인원별 정산 요약</h4>
            <div style={{ display: "grid", gap: "8px" }}>
              {members.map((member) => {
                const memberShare = calculatedShares[member.id] || 0;
                const memberBaseShare = Math.round(memberShare * currentFxRate);
                return (
                  <div key={member.id} className="flex justify-between items-center" style={{ fontSize: "14px", padding: "6px 0", borderBottom: "1px solid var(--bg)" }}>
                    <span>{member.name}</span>
                    <span className="font-bold">
                      {currencySymbol(expense.currency)}{" "}
                      {Math.round(memberShare).toLocaleString()}
                      {expense.currency !== trip.baseCurrency && (
                        <span style={{ fontSize: "11px", color: "var(--muted)", fontWeight: "normal", marginLeft: "6px" }}>
                          (≈ {currencySymbol(trip.baseCurrency)} {memberBaseShare.toLocaleString()})
                        </span>
                      )}
                    </span>
                  </div>
                );
              })}
            </div>
          </div>
        </>
      ) : (
        /* INDIVIDUAL EXCLUSION UI */
        <div
          className="card"
          style={{
            margin: "0 24px 20px",
            padding: "24px 20px",
            textAlign: "center",
            backgroundColor: "var(--accent-subtle)",
            borderColor: "var(--accent)",
            borderRadius: "16px"
          }}
        >
          <div style={{ fontSize: "16px", fontWeight: "bold", marginBottom: "8px", color: "var(--accent)" }}>
            개인 용도 지출
          </div>
          <p style={{ fontSize: "13px", color: "var(--muted)", margin: 0, lineHeight: "1.6" }}>
            이 지출은 개인 용도이므로 정산 대상에서 제외됩니다. <br />
            해당 금액 전체가 결제자(<strong>{members.find((m) => m.id === expense.paidBy)?.name || "지정되지 않음"}</strong>)의 개인 쇼핑/경비로 기록됩니다.
          </p>
        </div>
      )}

      {/* Submit Action */}
      {isPayer && (
        <form action={updateExpenseSplitAction} onSubmit={handleMissingSupabaseSubmit} style={{ padding: "0 24px" }}>
          {/* Payer Configuration Form */}
          <div className="card" style={{ padding: "20px", marginBottom: "16px", backgroundColor: "var(--surface)" }}>
            <h4 style={{ fontSize: "13px", fontWeight: "bold", marginBottom: "12px", color: "var(--fg)" }}>결제 정보 및 메모 수정</h4>
            
            <div className="input-group" style={{ marginBottom: "12px" }}>
              <label style={{ fontSize: "11px", fontWeight: "bold", color: "var(--muted)", display: "block", marginBottom: "4px" }}>결제 구분</label>
              <CustomSelect
                name="payerType"
                value={payerType}
                onChange={(val) => {
                  const newType = val as "individual" | "shared";
                  setPayerType(newType);
                  if (newType === "shared") {
                    setUsageType("shared"); // 공금일 때는 공동용도로 강제 고정
                  }
                }}
                options={[
                  { value: "individual", label: "개인돈" },
                  ...(isUserTreasurer ? [{ value: "shared", label: "공금 (총무 전용)" }] : [])
                ]}
                disabled={!isPayer}
              />
            </div>

            <div className="input-group" style={{ marginBottom: "12px" }}>
              <label style={{ fontSize: "11px", fontWeight: "bold", color: "var(--muted)", display: "block", marginBottom: "4px" }}>지출 용도</label>
              <CustomSelect
                name="usageType"
                value={usageType}
                onChange={(val) => {
                  const newUsage = val as "shared" | "individual";
                  setUsageType(newUsage);
                  if (newUsage === "individual") {
                    setSplitType("equal");
                    setEqualParticipants([expense.paidBy]);
                  }
                }}
                disabled={payerType === "shared" || !isPayer}
                options={[
                  { value: "shared", label: "공동 용도 (정산 대상)" },
                  { value: "individual", label: "개인 용도 (쇼핑 등)" }
                ]}
              />
            </div>

            <div className="input-group" style={{ marginBottom: "0" }}>
              <label style={{ fontSize: "11px", fontWeight: "bold", color: "var(--muted)", display: "block", marginBottom: "4px" }}>메모</label>
              <textarea
                placeholder="지출에 대한 메모를 작성해보세요..."
                value={noteText}
                onChange={(e) => setNoteText(e.target.value)}
                style={{ minHeight: "60px", padding: "10px", borderRadius: "10px", border: "1px solid var(--border)", width: "100%", backgroundColor: "var(--bg)", fontSize: "12px" }}
              />
            </div>
          </div>

          <input type="hidden" name="tripId" value={trip.id} />
          <input type="hidden" name="expenseId" value={expense.id} />
          <input type="hidden" name="splitType" value={splitType} />
          <input type="hidden" name="participantsJson" value={participantsJson} />
          <input type="hidden" name="itemsJson" value={itemsJson} />
          <input type="hidden" name="memo" value={packedMemo} />

          <button
            type="submit"
            className="btn-primary"
            disabled={splitType === "item" && !isSumMatched}
            style={{
              width: "100%",
              opacity: (splitType === "item" && !isSumMatched) ? 0.5 : 1
            }}
          >
            정산 방식 및 정보 저장
          </button>
        </form>
      )}

      <TripNav tripId={trip.id} />
    </div>
  );
}
