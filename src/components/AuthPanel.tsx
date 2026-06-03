"use client";

import { useState } from "react";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";

type AuthStatus =
  | { readonly kind: "idle" }
  | { readonly kind: "missing-env" }
  | { readonly kind: "error"; readonly message: string };

export function AuthPanel() {
  const [status, setStatus] = useState<AuthStatus>({ kind: "idle" });

  async function signInWithGoogle(): Promise<void> {
    const supabase = createSupabaseBrowserClient();
    if (supabase === null) {
      setStatus({ kind: "missing-env" });
      return;
    }
    const { error } = await supabase.auth.signInWithOAuth({ 
      provider: "google",
      options: {
        redirectTo: `${window.location.origin}/trips` // 로그인 성공 시 즉시 /trips 목록으로 리다이렉트
      }
    });
    if (error !== null) {
      setStatus({ kind: "error", message: error.message });
    }
  }

  return (
    <div style={{ display: "flex", flexDirection: "column", gap: "16px", width: "100%", marginTop: "24px" }}>
      <button 
        type="button" 
        onClick={() => void signInWithGoogle()}
        style={{
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          gap: "12px",
          width: "100%",
          height: "50px",
          borderRadius: "14px",
          border: "1px solid var(--border)",
          backgroundColor: "#ffffff",
          color: "#3c4043",
          fontSize: "15px",
          fontWeight: 700,
          cursor: "pointer",
          boxShadow: "var(--shadow-sm)",
          transition: "all 0.2s ease"
        }}
      >
        <svg width="18" height="18" viewBox="0 0 18 18">
          <path fill="#4285F4" d="M17.64 9.2c0-.63-.06-1.25-.16-1.84H9v3.47h4.84c-.21 1.12-.84 2.07-1.79 2.7v2.24h2.9c1.7-1.57 2.69-3.88 2.69-6.57zm-8.64 8.8c2.43 0 4.47-.8 5.96-2.18l-2.9-2.24c-.8.54-1.84.87-3.06.87-2.35 0-4.33-1.58-5.04-3.71H1.05v2.3C2.53 15.93 5.51 18 9 18z"/>
          <path fill="#34A853" d="M3.96 10.74A5.37 5.37 0 0 1 3.6 9c0-.6.1-1.2.27-1.74V4.96H1.05A8.99 8.99 0 0 0 0 9c0 1.54.39 3.01 1.05 4.3l2.91-2.26z"/>
          <path fill="#FBBC05" d="M9 3.58c1.32 0 2.5.45 3.44 1.35l2.58-2.59C13.47.89 11.43 0 9 0 5.51 0 2.53 2.07 1.05 4.96L3.96 7.2C4.67 5.08 6.65 3.58 9 3.58z"/>
        </svg>
        Google로 시작하기
      </button>
      {status.kind === "missing-env" && (
        <p style={{ fontSize: "12px", color: "var(--muted)", textAlign: "center", margin: 0, lineHeight: "1.4" }}>
          💡 Supabase URL/Key가 설정되지 않아 현재 <strong>데모 체험 모드</strong>로 구동 중입니다.
        </p>
      )}
      {status.kind === "error" && (
        <p style={{ fontSize: "12px", color: "var(--danger)", textAlign: "center", margin: 0 }}>
          ⚠️ {status.message}
        </p>
      )}
    </div>
  );
}
