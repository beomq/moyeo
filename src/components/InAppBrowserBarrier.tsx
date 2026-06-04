"use client";

import { useEffect } from "react";

export function InAppBrowserBarrier() {
  useEffect(() => {
    const userAgent = navigator.userAgent || navigator.vendor || (window as any).opera;
    const isKakaoTalk = /KAKAOTALK/i.test(userAgent);

    if (isKakaoTalk) {
      const currentUrl = window.location.href;
      const isIos = /iPhone|iPad|iPod/i.test(userAgent);

      if (isIos) {
        // iOS 카카오톡 외부 브라우저(Safari) 오픈 스키마
        window.location.href = `kakaotalk://web/openExternalApp?url=${encodeURIComponent(currentUrl)}`;
      } else {
        // Android 카카오톡 외부 브라우저(Chrome 패키지 명시) 오픈 스키마
        const rawUrl = currentUrl.replace(/^https?:\/\//, "");
        window.location.href = `intent://${rawUrl}#Intent;scheme=https;package=com.android.chrome;end`;
      }
    }
  }, []);

  return null;
}
