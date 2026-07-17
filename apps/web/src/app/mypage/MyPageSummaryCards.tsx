"use client";

import Link from "next/link";
import type { CategorySummary, CompanionInfo } from "./myPageViewTypes";

type MyPageSummaryCardsProps = {
  readonly categories: readonly CategorySummary[];
  readonly categoryColors: Readonly<Record<string, string>>;
  readonly companions: readonly CompanionInfo[];
  readonly isWithdrawing: boolean;
  readonly onLogoutClick: () => void;
  readonly onPushToggle: () => Promise<void>;
  readonly onWithdrawClick: () => void;
  readonly pushEnabled: boolean;
  readonly pushSupported: boolean;
  readonly totalSpending: number;
};

export function MyPageSummaryCards({
  categories,
  categoryColors,
  companions,
  isWithdrawing,
  onLogoutClick,
  onPushToggle,
  onWithdrawClick,
  pushEnabled,
  pushSupported,
  totalSpending,
}: MyPageSummaryCardsProps) {
  return (
    <>
      <div className="card" style={{ padding: "16px 20px", borderRadius: "24px", marginBottom: "20px", border: "1px solid var(--border)", boxShadow: "var(--shadow-sm)", display: "flex", justifyContent: "space-between", alignItems: "center" }}>
        <div style={{ textAlign: "left" }}>
          <div style={{ fontSize: "14px", fontWeight: 700, color: "var(--fg)" }}>실시간 푸시 알림 받기</div>
          <div style={{ fontSize: "11px", color: "var(--muted)", marginTop: "2px", wordBreak: "keep-all" }}>
            {pushSupported ? "멤버 합류, 회비 요청 및 정산 독촉 알림 수신" : "이 브라우저는 알림을 지원하지 않습니다."}
          </div>
        </div>
        {pushSupported && (
          <button
            type="button"
            onClick={onPushToggle}
            style={{
              border: "none",
              backgroundColor: pushEnabled ? "var(--secondary-subtle)" : "var(--border)",
              color: pushEnabled ? "var(--secondary)" : "var(--muted)",
              padding: "8px 14px",
              borderRadius: "10px",
              fontSize: "12px",
              fontWeight: "bold",
              cursor: "pointer",
              display: "flex",
              alignItems: "center",
              gap: "6px",
              transition: "all 0.2s ease"
            }}
          >
            <i className={pushEnabled ? "fa-solid fa-bell" : "fa-regular fa-bell-slash"}></i>
            {pushEnabled ? "활성화됨" : "비활성화"}
          </button>
        )}
      </div>

      <div className="card" style={{ padding: "20px", borderRadius: "24px", marginBottom: "20px", border: "1px solid var(--border)", boxShadow: "var(--shadow-sm)" }}>
        <div style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", marginBottom: "6px", textTransform: "uppercase" }}>여행 누적 총 지출</div>
        <h3 style={{ fontSize: "28px", fontWeight: 900, color: "var(--fg)", fontFamily: "var(--font-mono)" }}>
          ₩ {totalSpending.toLocaleString()}
        </h3>
        <p style={{ fontSize: "12px", color: "var(--muted)", marginTop: "4px" }}>등록된 모든 여행 경비의 합산(원화 환산 기준)</p>
      </div>

      <div className="card" style={{ padding: "20px", borderRadius: "24px", marginBottom: "20px", border: "1px solid var(--border)", boxShadow: "var(--shadow-sm)" }}>
        <div style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", marginBottom: "16px", textTransform: "uppercase" }}>
          카테고리별 지출 통계
        </div>
        {totalSpending === 0 ? (
          <p style={{ fontSize: "13px", color: "var(--muted)", textAlign: "center", padding: "12px 0" }}>등록된 지출 내역이 없습니다.</p>
        ) : (
          <div style={{ display: "flex", flexDirection: "column", gap: "14px" }}>
            {categories.map(({ category, amount, percentage }) => (
              <div key={category}>
                <div style={{ display: "flex", justifyContent: "space-between", fontSize: "13px", marginBottom: "6px" }}>
                  <span style={{ fontWeight: 700, color: "var(--fg)" }}>{category}</span>
                  <span className="text-muted">
                    ₩ {amount.toLocaleString()} ({percentage}%)
                  </span>
                </div>
                <div style={{ height: "8px", borderRadius: "4px", backgroundColor: "var(--bg)", overflow: "hidden", border: "1px solid var(--border)" }}>
                  <div style={{
                    width: `${percentage}%`,
                    height: "100%",
                    backgroundColor: categoryColors[category] || "var(--muted)",
                    borderRadius: "4px"
                  }} />
                </div>
              </div>
            ))}
          </div>
        )}
      </div>

      <div className="card" style={{ padding: "20px", borderRadius: "24px", marginBottom: "24px", border: "1px solid var(--border)", boxShadow: "var(--shadow-sm)" }}>
        <div style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", marginBottom: "16px", textTransform: "uppercase" }}>
          함께한 동행자 목록
        </div>
        {companions.length === 0 ? (
          <p style={{ fontSize: "13px", color: "var(--muted)", textAlign: "center", padding: "12px 0" }}>아직 등록된 다른 멤버가 없습니다.</p>
        ) : (
          <div style={{ display: "flex", flexDirection: "column", gap: "12px" }}>
            {companions.map((companion) => (
              <div key={companion.name} style={{ display: "flex", alignItems: "center", gap: "12px", padding: "10px 0", borderBottom: "1px dashed var(--border)" }}>
                <div style={{ flex: 1 }}>
                  <span style={{ fontSize: "14px", fontWeight: 800, color: "var(--fg)", display: "block" }}>{companion.name}</span>
                  <span style={{ fontSize: "11px", color: "var(--muted)" }}>
                    함께한 여행: {companion.trips.join(", ")}
                  </span>
                </div>
                <span style={{ fontSize: "12px", fontWeight: 700, color: "var(--accent)", backgroundColor: "var(--accent-subtle)", padding: "4px 10px", borderRadius: "8px" }}>
                  {companion.count}회
                </span>
              </div>
            ))}
          </div>
        )}
      </div>

      <div style={{ display: "flex", flexDirection: "column", gap: "10px" }}>
        <button
          className="btn-secondary"
          onClick={onLogoutClick}
          style={{
            width: "100%",
            padding: "14px",
            borderRadius: "14px",
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            gap: "8px",
            fontWeight: 700,
            fontSize: "14px",
            color: "#dc2626",
            border: "1px solid var(--border)"
          }}
        >
          <i className="fa-solid fa-right-from-bracket"></i> 로그아웃
        </button>
        <Link
          href="/trips"
          prefetch={false}
          className="btn-primary"
          style={{
            width: "100%",
            padding: "14px",
            borderRadius: "14px",
            fontWeight: 800,
            fontSize: "14px",
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            textDecoration: "none"
          }}
        >
          메인 목록으로 돌아가기
        </Link>
        <button
          type="button"
          onClick={onWithdrawClick}
          disabled={isWithdrawing}
          style={{
            marginTop: "20px",
            fontSize: "12px",
            color: "var(--muted)",
            background: "none",
            border: "none",
            cursor: "pointer",
            textDecoration: "underline",
            textAlign: "center",
            width: "100%",
            fontWeight: "bold",
            opacity: isWithdrawing ? 0.6 : 1
          }}
        >
          {isWithdrawing ? "탈퇴 처리 중..." : "회원 탈퇴"}
        </button>
      </div>
    </>
  );
}
