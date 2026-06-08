"use client";

import { useEffect, useState } from "react";
import { subscribeUserToPush } from "@/lib/push";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";

const PROMPTED_KEY = "moyeo-notif-prompted";

export function NotificationPermissionPrompt() {
  const [show, setShow] = useState(false);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (typeof window === "undefined") return;
    if (!("Notification" in window) || !("PushManager" in window)) return;

    // 이미 권한을 정했거나(허용/거부) 한 번 안내했으면 표시하지 않음
    if (Notification.permission !== "default") return;
    if (localStorage.getItem(PROMPTED_KEY) === "1") return;

    // 로그인된 사용자에게만 (게스트/로그인 화면에서는 안 띄움)
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    supabase.auth.getSession().then(({ data }) => {
      if (data.session) {
        // 진입 직후 너무 급하지 않게 약간의 딜레이
        setTimeout(() => setShow(true), 1200);
      }
    });
  }, []);

  function dismiss() {
    localStorage.setItem(PROMPTED_KEY, "1");
    setShow(false);
  }

  async function handleAllow() {
    if (busy) return;
    setBusy(true);
    try {
      const ok = await subscribeUserToPush();
      localStorage.setItem(PROMPTED_KEY, "1");
      setShow(false);
      if (!ok && Notification.permission === "denied") {
        // 사용자가 거부한 경우 — 조용히 닫음 (이미 dismiss 처리)
      }
    } finally {
      setBusy(false);
    }
  }

  if (!show) return null;

  return (
    <div
      style={{
        position: "fixed",
        left: 0,
        right: 0,
        bottom: 0,
        zIndex: 9000,
        display: "flex",
        justifyContent: "center",
        padding: "0 16px",
        paddingBottom: "calc(env(safe-area-inset-bottom, 16px) + 16px)",
        animation: "notifSlideUp 0.3s ease-out"
      }}
    >
      <div
        style={{
          width: "100%",
          maxWidth: "440px",
          background: "var(--surface)",
          borderRadius: "20px",
          padding: "18px 18px 16px",
          boxShadow: "0 12px 40px rgba(0,0,0,0.18)",
          border: "1px solid var(--border)"
        }}
      >
        <div style={{ display: "flex", gap: "12px", alignItems: "flex-start", marginBottom: "14px" }}>
          <div
            style={{
              width: "44px",
              height: "44px",
              borderRadius: "14px",
              background: "var(--accent-subtle)",
              color: "var(--accent)",
              display: "flex",
              alignItems: "center",
              justifyContent: "center",
              fontSize: "20px",
              flexShrink: 0
            }}
          >
            <i className="fa-solid fa-bell"></i>
          </div>
          <div>
            <div style={{ fontSize: "15px", fontWeight: 800, color: "var(--fg)", marginBottom: "2px" }}>여행 알림 받기</div>
            <div style={{ fontSize: "12px", color: "var(--muted)", lineHeight: "1.5" }}>
              멤버 합류, 회비 요청, 정산 독촉 알림을 놓치지 마세요.
            </div>
          </div>
        </div>
        <div style={{ display: "flex", gap: "8px" }}>
          <button
            type="button"
            onClick={dismiss}
            className="btn-secondary"
            style={{ flex: 1, padding: "11px", fontSize: "13px" }}
          >
            나중에
          </button>
          <button
            type="button"
            onClick={handleAllow}
            disabled={busy}
            className="btn-primary"
            style={{ flex: 2, padding: "11px", fontSize: "13px" }}
          >
            {busy ? "설정 중..." : "알림 켜기"}
          </button>
        </div>
      </div>
      <style>{`
        @keyframes notifSlideUp {
          from { transform: translateY(20px); opacity: 0; }
          to { transform: translateY(0); opacity: 1; }
        }
      `}</style>
    </div>
  );
}
