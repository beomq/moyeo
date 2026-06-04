"use client";

import { AuthPanel } from "@/components/AuthPanel";

export function LoginScreen() {
  return (
    <div
      className="login-container"
      style={{
        justifyContent: "center",
        minHeight: "100vh",
        position: "relative",
        overflow: "hidden",
        display: "flex",
        flexDirection: "column",
        alignItems: "center",
        padding: "48px 28px"
      }}
    >
      <div style={{
        position: "absolute",
        top: "-10%",
        left: "-20%",
        width: "300px",
        height: "300px",
        borderRadius: "50%",
        background: "radial-gradient(circle, rgba(59, 98, 217, 0.08) 0%, rgba(255,255,255,0) 70%)",
        filter: "blur(40px)",
        zIndex: 0,
        pointerEvents: "none"
      }} />
      <div style={{
        position: "absolute",
        bottom: "10%",
        right: "-20%",
        width: "350px",
        height: "350px",
        borderRadius: "50%",
        background: "radial-gradient(circle, rgba(74, 222, 128, 0.05) 0%, rgba(255,255,255,0) 70%)",
        filter: "blur(50px)",
        zIndex: 0,
        pointerEvents: "none"
      }} />

      <div className="brand-section" style={{ zIndex: 1, width: "100%", textShadow: "none", marginBottom: "0" }}>
        <div style={{
          display: "flex",
          justifyContent: "center",
          marginBottom: "24px"
        }}>
          <div style={{
            width: "88px",
            height: "88px",
            borderRadius: "24px",
            backgroundColor: "#ffffff",
            boxShadow: "0 12px 32px rgba(0, 0, 0, 0.06), 0 2px 6px rgba(0, 0, 0, 0.02)",
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            border: "1px solid rgba(0, 0, 0, 0.03)",
            overflow: "hidden"
          }}>
            <img
              src="/login_logo.png"
              alt="모여행 로고"
              style={{
                width: "100%",
                height: "100%",
                objectFit: "cover",
                borderRadius: "24px"
              }}
            />
          </div>
        </div>

        <h1 style={{ fontSize: "30px", fontWeight: 900, color: "var(--fg)", letterSpacing: "-0.05em", textAlign: "center" }}>
          모여행
        </h1>
        <p style={{ marginTop: "10px", fontSize: "15px", color: "var(--muted)", fontWeight: "500", textAlign: "center" }}>
          함께 떠나는 설렘, 기록의 즐거움
        </p>
      </div>

      <div style={{ zIndex: 1, display: "flex", flexDirection: "column", gap: "16px", marginTop: "32px", width: "100%" }}>
        <p className="text-center text-sm text-muted" style={{ lineHeight: 1.6, padding: "0 8px", margin: 0 }}>
          일정, 장소, 경비, 사진을 초대된 멤버와 실시간으로 공유하고 함께 작성하는 여행 오퍼레이팅 시스템
        </p>
        <AuthPanel />
        <button
          type="button"
          onClick={() => window.dispatchEvent(new CustomEvent("pwa-prompt-open"))}
          style={{
            marginTop: "12px",
            background: "none",
            border: "none",
            color: "var(--accent)",
            fontSize: "13px",
            fontWeight: "bold",
            textDecoration: "underline",
            cursor: "pointer",
            textAlign: "center"
          }}
        >
          홈 화면에 앱 추가하기 (가이드 보기)
        </button>
      </div>
    </div>
  );
}
