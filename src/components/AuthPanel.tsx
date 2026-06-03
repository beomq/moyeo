"use client";

import { useState } from "react";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";

type AuthStatus =
  | { readonly kind: "idle" }
  | { readonly kind: "missing-env" }
  | { readonly kind: "sent"; readonly email: string }
  | { readonly kind: "error"; readonly message: string };

export function AuthPanel() {
  const [status, setStatus] = useState<AuthStatus>({ kind: "idle" });

  async function sendMagicLink(formData: FormData): Promise<void> {
    const emailValue = formData.get("email");
    if (typeof emailValue !== "string" || emailValue.length === 0) {
      setStatus({ kind: "error", message: "이메일을 입력해주세요." });
      return;
    }
    const supabase = createSupabaseBrowserClient();
    if (supabase === null) {
      setStatus({ kind: "missing-env" });
      return;
    }
    const { error } = await supabase.auth.signInWithOtp({ email: emailValue });
    if (error !== null) {
      setStatus({ kind: "error", message: error.message });
      return;
    }
    setStatus({ kind: "sent", email: emailValue });
  }

  async function signInWithGoogle(): Promise<void> {
    const supabase = createSupabaseBrowserClient();
    if (supabase === null) {
      setStatus({ kind: "missing-env" });
      return;
    }
    const { error } = await supabase.auth.signInWithOAuth({ provider: "google" });
    if (error !== null) {
      setStatus({ kind: "error", message: error.message });
    }
  }

  return (
    <form className="stacked-form" action={sendMagicLink}>
      <label>
        이메일
        <input name="email" type="email" placeholder="you@example.com" />
      </label>
      <button className="button button--dark" type="submit">
        매직 링크 보내기
      </button>
      <button className="button button--light" type="button" onClick={() => void signInWithGoogle()}>
        Google로 로그인
      </button>
      {status.kind === "idle" ? null : <p className="auth-status">{statusText(status)}</p>}
    </form>
  );
}

function statusText(status: AuthStatus): string {
  switch (status.kind) {
    case "idle":
      return "";
    case "missing-env":
      return "Supabase 환경변수가 없어 데모 모드로 실행 중입니다.";
    case "sent":
      return `${status.email}로 로그인 링크를 보냈습니다.`;
    case "error":
      return status.message;
  }
}
