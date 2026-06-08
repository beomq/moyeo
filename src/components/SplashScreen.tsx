"use client";

import { useEffect, useState } from "react";

export function SplashScreen() {
  const [visible, setVisible] = useState(false);
  const [fading, setFading] = useState(false);

  useEffect(() => {
    if (typeof window === "undefined") return;

    // PWA standalone(홈 화면 추가 앱) 모드에서 진입했을 때만 스플래시 표시
    const isStandalone =
      window.matchMedia("(display-mode: standalone)").matches ||
      (window.navigator as unknown as { standalone?: boolean }).standalone === true;

    if (!isStandalone) return;

    // 세션당 1회만 표시 (앱 콜드 스타트)
    if (sessionStorage.getItem("moyeo-splash-shown") === "1") return;
    sessionStorage.setItem("moyeo-splash-shown", "1");

    setVisible(true);
    const fadeTimer = setTimeout(() => setFading(true), 1100);
    const hideTimer = setTimeout(() => setVisible(false), 1500);
    return () => {
      clearTimeout(fadeTimer);
      clearTimeout(hideTimer);
    };
  }, []);

  if (!visible) return null;

  return (
    <div
      style={{
        position: "fixed",
        inset: 0,
        zIndex: 99999,
        backgroundColor: "#f4efe4",
        display: "flex",
        flexDirection: "column",
        alignItems: "center",
        justifyContent: "center",
        gap: "20px",
        opacity: fading ? 0 : 1,
        transition: "opacity 0.4s ease",
        pointerEvents: "none"
      }}
    >
      <img
        src="/moyeo_logo.png"
        alt="모여행"
        style={{
          width: "96px",
          height: "96px",
          borderRadius: "24px",
          boxShadow: "0 8px 30px rgba(0,0,0,0.12)",
          animation: "splashPop 0.5s ease-out"
        }}
      />
      <div style={{ fontSize: "20px", fontWeight: 900, color: "#3b3b3b", letterSpacing: "0.02em" }}>모여행</div>
      <style>{`
        @keyframes splashPop {
          0% { transform: scale(0.7); opacity: 0; }
          60% { transform: scale(1.05); opacity: 1; }
          100% { transform: scale(1); opacity: 1; }
        }
      `}</style>
    </div>
  );
}
