"use client";

import { useEffect, useRef } from "react";
import { acceptInviteAction } from "@/app/actions";

type AutoAcceptInviteProps = {
  readonly token: string;
};

// 로그인 흐름(로그인하고 참여하기)으로 돌아온 사용자는 의사를 이미 표현했으므로
// 초대 페이지에 도착하는 즉시 수락 폼을 자동 제출한다. (성공 시 서버 액션이 여행 대시보드로 리다이렉트)
export function AutoAcceptInvite({ token }: AutoAcceptInviteProps) {
  const formRef = useRef<HTMLFormElement>(null);
  const submittedRef = useRef(false);

  useEffect(() => {
    if (submittedRef.current) {
      return;
    }
    submittedRef.current = true;
    formRef.current?.requestSubmit();
  }, []);

  return (
    <form ref={formRef} action={acceptInviteAction}>
      <input type="hidden" name="token" value={token} />
      <div
        className="auth-status"
        style={{ backgroundColor: "var(--accent-subtle)", color: "var(--accent)", padding: "14px", borderRadius: "12px", fontWeight: 700 }}
      >
        <i className="fa-solid fa-spinner fa-spin" style={{ marginRight: "8px" }}></i>
        초대를 수락하는 중입니다...
      </div>
    </form>
  );
}
