"use client";

import { useEffect, useState } from "react";
import { getPushSubscriptionState, subscribeUserToPush, unsubscribeUserFromPush } from "@/lib/push";

export function NotificationBell() {
  const [pushEnabled, setPushEnabled] = useState(false);
  const [pushSupported, setPushSupported] = useState(true);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    if (typeof window === "undefined" || !("PushManager" in window)) {
      setPushSupported(false);
      return;
    }
    getPushSubscriptionState().then((state) => {
      setPushEnabled(state.hasSubscription);
    });
  }, []);

  async function handleToggle() {
    if (busy) return;
    setBusy(true);
    try {
      if (pushEnabled) {
        const ok = await unsubscribeUserFromPush();
        if (ok) setPushEnabled(false);
        else alert("알림 해제에 실패했습니다.");
      } else {
        const ok = await subscribeUserToPush();
        if (ok) setPushEnabled(true);
        else alert("알림 활성화에 실패했습니다. (브라우저 알림 권한 허용이 필요합니다)");
      }
    } finally {
      setBusy(false);
    }
  }

  if (!pushSupported) return null;

  return (
    <button
      type="button"
      onClick={handleToggle}
      disabled={busy}
      aria-label={pushEnabled ? "알림 끄기" : "알림 켜기"}
      style={{
        position: "relative",
        width: "40px",
        height: "40px",
        borderRadius: "50%",
        backgroundColor: pushEnabled ? "var(--secondary-subtle)" : "var(--bg)",
        color: pushEnabled ? "var(--secondary)" : "var(--muted)",
        border: "1px solid var(--border)",
        display: "flex",
        alignItems: "center",
        justifyContent: "center",
        boxShadow: "var(--shadow-sm)",
        cursor: busy ? "default" : "pointer",
        opacity: busy ? 0.6 : 1,
        transition: "all 0.2s ease"
      }}
    >
      <i className={pushEnabled ? "fa-solid fa-bell" : "fa-regular fa-bell"} style={{ fontSize: "16px" }}></i>
      {!pushEnabled && (
        <span
          style={{
            position: "absolute",
            top: "8px",
            right: "9px",
            width: "7px",
            height: "7px",
            borderRadius: "50%",
            backgroundColor: "var(--danger)",
            border: "1.5px solid var(--surface)"
          }}
        />
      )}
    </button>
  );
}
