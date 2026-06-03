"use client";

import { useState } from "react";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";

type AuthStatus =
  | { readonly kind: "idle" }
  | { readonly kind: "missing-env" }
  | { readonly kind: "error"; readonly message: string };

export function AuthPanel() {
  const [status, setStatus] = useState<AuthStatus>({ kind: "idle" });

  async function signInWithOAuth(provider: "google" | "kakao" | "naver"): Promise<void> {
    const supabase = createSupabaseBrowserClient();
    if (supabase === null) {
      setStatus({ kind: "missing-env" });
      return;
    }
    const { error } = await supabase.auth.signInWithOAuth({ 
      provider: provider as any,
      options: {
        redirectTo: `${window.location.origin}/auth/callback`
      }
    });
    if (error !== null) {
      setStatus({ kind: "error", message: error.message });
    }
  }

  return (
    <div style={{ display: "flex", flexDirection: "column", gap: "12px", width: "100%", marginTop: "24px" }}>
      {/* 1. 카카오 로그인 버튼 */}
      <button 
        type="button" 
        onClick={() => void signInWithOAuth("kakao")}
        style={{
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          gap: "10px",
          width: "100%",
          height: "52px",
          borderRadius: "14px",
          border: "none",
          backgroundColor: "#FEE500",
          color: "#191919",
          fontSize: "15px",
          fontWeight: 800,
          cursor: "pointer",
          boxShadow: "0 2px 8px rgba(254, 229, 0, 0.15)",
          transition: "all 0.2s ease"
        }}
      >
        <svg viewBox="0 0 24 24" width="20" height="20" fill="currentColor">
          <path d="M12 3c-4.97 0-9 3.185-9 7.115 0 2.557 1.707 4.8 4.27 6.054-.188.702-.68 2.531-.777 2.87-.123.435.148.42.311.311.129-.086 2.052-1.393 2.87-1.95.433.06.879.092 1.326.092 4.97 0 9-3.185 9-7.115C21 6.185 16.97 3 12 3z"/>
        </svg>
        카카오톡으로 시작하기
      </button>

      {/* 2. 네이버 로그인 버튼 */}
      <button 
        type="button" 
        onClick={() => void signInWithOAuth("naver")}
        style={{
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          gap: "10px",
          width: "100%",
          height: "52px",
          borderRadius: "14px",
          border: "none",
          backgroundColor: "#03C75A",
          color: "#ffffff",
          fontSize: "15px",
          fontWeight: 800,
          cursor: "pointer",
          boxShadow: "0 2px 8px rgba(3, 199, 90, 0.15)",
          transition: "all 0.2s ease"
        }}
      >
        <svg viewBox="0 0 24 24" width="16" height="16" fill="currentColor">
          <path d="M14.29 2.4v10.35L9.7 2.4H3v19.2h6.71V11.25l4.6 10.35H21V2.4h-6.71z"/>
        </svg>
        네이버로 시작하기
      </button>

      {/* 3. Google 로그인 버튼 */}
      <button 
        type="button" 
        onClick={() => void signInWithOAuth("google")}
        style={{
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          gap: "10px",
          width: "100%",
          height: "52px",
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
        <div style={{
          marginTop: "8px",
          padding: "12px",
          backgroundColor: "var(--accent-subtle)",
          borderRadius: "12px",
          border: "1px solid rgba(59, 98, 217, 0.1)"
        }}>
          <p style={{ fontSize: "12px", color: "var(--accent)", textAlign: "center", margin: 0, lineHeight: "1.5", fontWeight: "bold" }}>
            💡 Supabase 설정이 감지되지 않아 현재 임시 데모 모드로 구동 중입니다.
          </p>
        </div>
      )}
      {status.kind === "error" && (
        <p style={{ fontSize: "12px", color: "var(--danger)", textAlign: "center", margin: 0 }}>
          ⚠️ {status.message}
        </p>
      )}
    </div>
  );
}
