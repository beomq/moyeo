"use client";

import { useEffect, useState, useCallback } from "react";
import { getPushSubscriptionState, subscribeUserToPush, unsubscribeUserFromPush } from "@/lib/push";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";
import type { AppNotification } from "@/lib/types";

export function NotificationBell() {
  const [pushEnabled, setPushEnabled] = useState(false);
  const [pushSupported, setPushSupported] = useState(true);
  const [pushBusy, setPushBusy] = useState(false);
  const [open, setOpen] = useState(false);
  const [items, setItems] = useState<AppNotification[]>([]);
  const [loading, setLoading] = useState(false);

  const unreadCount = items.filter((n) => !n.isRead).length;

  const loadNotifications = useCallback(async () => {
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;
    setLoading(true);
    const { data } = await supabase
      .from("notifications")
      .select("*")
      .order("created_at", { ascending: false })
      .limit(50);
    if (data) {
      setItems(data.map((row) => ({
        id: row.id,
        tripId: row.trip_id,
        type: row.type,
        title: row.title,
        body: row.body,
        url: row.url,
        isRead: row.is_read,
        createdAt: row.created_at
      })));
    }
    setLoading(false);
  }, []);

  useEffect(() => {
    if (typeof window !== "undefined" && "PushManager" in window) {
      getPushSubscriptionState().then((state) => setPushEnabled(state.hasSubscription));
    } else {
      setPushSupported(false);
    }
    loadNotifications();
  }, [loadNotifications]);

  async function openSheet() {
    setOpen(true);
    await loadNotifications();
    // 열면 모두 읽음 처리
    const supabase = createSupabaseBrowserClient();
    if (supabase) {
      await supabase.from("notifications").update({ is_read: true }).eq("is_read", false);
      setItems((prev) => prev.map((n) => ({ ...n, isRead: true })));
    }
  }

  async function handlePushToggle() {
    if (pushBusy) return;
    setPushBusy(true);
    try {
      if (pushEnabled) {
        const ok = await unsubscribeUserFromPush();
        if (ok) setPushEnabled(false); else alert("알림 해제에 실패했습니다.");
      } else {
        const ok = await subscribeUserToPush();
        if (ok) setPushEnabled(true); else alert("알림 활성화에 실패했습니다. (브라우저 알림 권한 허용이 필요합니다)");
      }
    } finally {
      setPushBusy(false);
    }
  }

  function timeAgo(iso: string): string {
    const diff = Date.now() - new Date(iso).getTime();
    const min = Math.floor(diff / 60000);
    if (min < 1) return "방금";
    if (min < 60) return `${min}분 전`;
    const hr = Math.floor(min / 60);
    if (hr < 24) return `${hr}시간 전`;
    const day = Math.floor(hr / 24);
    return `${day}일 전`;
  }

  return (
    <>
      <button
        type="button"
        onClick={openSheet}
        aria-label="알림"
        style={{
          position: "relative", width: "40px", height: "40px", borderRadius: "50%",
          backgroundColor: "var(--bg)", color: "var(--fg)", border: "1px solid var(--border)",
          display: "flex", alignItems: "center", justifyContent: "center",
          boxShadow: "var(--shadow-sm)", cursor: "pointer"
        }}
      >
        <i className="fa-regular fa-bell" style={{ fontSize: "16px" }}></i>
        {unreadCount > 0 && (
          <span style={{
            position: "absolute", top: "-2px", right: "-2px", minWidth: "16px", height: "16px",
            padding: "0 4px", borderRadius: "8px", backgroundColor: "var(--danger)", color: "white",
            fontSize: "10px", fontWeight: 800, display: "flex", alignItems: "center", justifyContent: "center",
            border: "1.5px solid var(--surface)"
          }}>{unreadCount > 9 ? "9+" : unreadCount}</span>
        )}
      </button>

      {open && (
        <div style={{ position: "fixed", inset: 0, background: "rgba(0,0,0,0.5)", zIndex: 9500, display: "flex", alignItems: "flex-end" }} onClick={() => setOpen(false)}>
          <div style={{ width: "100%", maxWidth: "440px", margin: "0 auto", background: "var(--surface)", borderRadius: "24px 24px 0 0", maxHeight: "80vh", display: "flex", flexDirection: "column" }} onClick={(e) => e.stopPropagation()}>
            {/* 헤더 */}
            <div style={{ padding: "20px 20px 12px", borderBottom: "1px solid var(--border)", display: "flex", justifyContent: "space-between", alignItems: "center" }}>
              <h3 style={{ fontSize: "17px", fontWeight: 800, margin: 0 }}>알림</h3>
              {pushSupported && (
                <button onClick={handlePushToggle} disabled={pushBusy}
                  style={{ border: "none", cursor: "pointer", padding: "6px 12px", borderRadius: "10px", fontSize: "12px", fontWeight: 800,
                    display: "flex", alignItems: "center", gap: "6px",
                    background: pushEnabled ? "var(--secondary-subtle)" : "var(--bg)", color: pushEnabled ? "var(--secondary)" : "var(--muted)" }}>
                  <i className={pushEnabled ? "fa-solid fa-bell" : "fa-regular fa-bell-slash"}></i>
                  {pushEnabled ? "알림 켜짐" : "알림 꺼짐"}
                </button>
              )}
            </div>
            {/* 목록 */}
            <div style={{ overflowY: "auto", padding: "8px 0 calc(env(safe-area-inset-bottom, 16px) + 16px)" }}>
              {loading ? (
                <div style={{ padding: "40px", textAlign: "center", color: "var(--muted)", fontSize: "13px" }}>
                  <i className="fa-solid fa-spinner fa-spin"></i>
                </div>
              ) : items.length === 0 ? (
                <div style={{ padding: "48px 24px", textAlign: "center" }}>
                  <div style={{ fontSize: "32px", marginBottom: "12px" }}>🔔</div>
                  <p style={{ fontSize: "13px", color: "var(--muted)", lineHeight: "1.6" }}>받은 알림이 없습니다.</p>
                </div>
              ) : (
                items.map((n) => (
                  <a key={n.id} href={n.url ?? "#"}
                    onClick={() => setOpen(false)}
                    style={{ display: "block", padding: "14px 20px", borderBottom: "1px solid var(--border)", textDecoration: "none", color: "inherit", background: n.isRead ? "transparent" : "var(--accent-subtle)" }}>
                    <div style={{ display: "flex", justifyContent: "space-between", alignItems: "baseline", marginBottom: "4px" }}>
                      <span style={{ fontSize: "14px", fontWeight: 800, color: "var(--fg)" }}>{n.title}</span>
                      <span style={{ fontSize: "11px", color: "var(--muted)", flexShrink: 0, marginLeft: "8px" }}>{timeAgo(n.createdAt)}</span>
                    </div>
                    <p style={{ fontSize: "12px", color: "var(--muted)", lineHeight: "1.5", margin: 0 }}>{n.body}</p>
                  </a>
                ))
              )}
            </div>
          </div>
        </div>
      )}
    </>
  );
}
