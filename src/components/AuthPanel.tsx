"use client";

import { useState, useEffect, useRef } from "react";
import { useRouter } from "next/navigation";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";

type AuthStatus =
  | { readonly kind: "idle" }
  | { readonly kind: "missing-env" }
  | { readonly kind: "pending-kakao" }
  | { readonly kind: "error"; readonly message: string };

export function AuthPanel() {
  const router = useRouter();
  const [status, setStatus] = useState<AuthStatus>({ kind: "idle" });
  const pollRef = useRef<ReturnType<typeof setInterval> | null>(null);

  // 카카오 인증 대기 중 세션 폴링 (deep link 복귀 실패 케이스 대응)
  useEffect(() => {
    if (status.kind !== "pending-kakao") {
      if (pollRef.current) clearInterval(pollRef.current);
      return;
    }
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;

    pollRef.current = setInterval(async () => {
      const { data } = await supabase.auth.getSession();
      if (data.session) {
        clearInterval(pollRef.current!);
        const next = new URLSearchParams(window.location.search).get("next") ?? "/trips";
        router.replace(next);
      }
    }, 2000);

    return () => { if (pollRef.current) clearInterval(pollRef.current); };
  }, [status.kind, router]);

  async function signInWithOAuth(provider: "google" | "kakao"): Promise<void> {
    const supabase = createSupabaseBrowserClient();
    if (supabase === null) {
      setStatus({ kind: "missing-env" });
      return;
    }

    const searchParams = new URLSearchParams(window.location.search);
    const nextParam = searchParams.get("next");
    const callbackUrl = new URL(`${window.location.origin}/auth/callback`);
    if (nextParam) {
      callbackUrl.searchParams.set("next", nextParam);
    }

    const { error } = await supabase.auth.signInWithOAuth({
      provider,
      options: {
        redirectTo: callbackUrl.toString()
      }
    });
    if (error !== null) {
      setStatus({ kind: "error", message: error.message });
    } else if (provider === "kakao") {
      // Kakao는 2차 인증 후 deep link 복귀가 실패하는 경우가 있어
      // 폴링으로 세션 감지해서 자동 이동
      setStatus({ kind: "pending-kakao" });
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

      {/* 카카오 2차 인증 대기 안내 */}
      {status.kind === "pending-kakao" && (
        <div style={{ padding: "14px", background: "#FFFDE7", borderRadius: "12px", border: "1px solid #FEE500", fontSize: "13px", color: "#5A4000", lineHeight: "1.6", textAlign: "center" }}>
          <div style={{ fontWeight: 800, marginBottom: "4px" }}>📱 카카오톡에서 인증을 완료해 주세요</div>
          <div style={{ color: "#7A5C00", fontSize: "12px" }}>인증 완료 후 자동으로 이동됩니다.<br/>화면이 이동하지 않으면 아래 버튼을 눌러주세요.</div>
          <button
            onClick={async () => {
              const supabase = createSupabaseBrowserClient();
              if (!supabase) return;
              const { data } = await supabase.auth.getSession();
              if (data.session) {
                const next = new URLSearchParams(window.location.search).get("next") ?? "/trips";
                router.replace(next);
              }
            }}
            style={{ marginTop: "10px", padding: "8px 20px", borderRadius: "10px", border: "none", background: "#FEE500", color: "#191919", fontWeight: 800, fontSize: "13px", cursor: "pointer" }}
          >
            인증 완료 후 이동하기
          </button>
        </div>
      )}

      {/* 2. Google 로그인 버튼 */}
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
            Supabase 로그인 설정이 감지되지 않았습니다. 환경변수를 확인해 주세요.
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
