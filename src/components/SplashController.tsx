"use client";

import { useEffect } from "react";

/**
 * SSR로 먼저 그려진 #moyeo-splash 를 React 마운트(앱 인터랙티브) 완료 시점에 제거한다.
 * layout 자식(children)의 effect가 먼저 실행된 뒤 이 컴포넌트의 effect가 실행되므로,
 * 페이지 콘텐츠가 마운트된 직후 스플래시가 사라진다. (시간 고정이 아닌 '준비됨' 기준)
 * 깜빡임 방지를 위해 최소 표시시간만 보장한다.
 */
export function SplashController() {
  useEffect(() => {
    const el = document.getElementById("moyeo-splash");
    if (!el) return;

    const start = (window as unknown as { __moyeoSplashStart?: number }).__moyeoSplashStart ?? Date.now();
    const MIN_SHOW = 450;
    const elapsed = Date.now() - start;
    const wait = Math.max(0, MIN_SHOW - elapsed);

    const fadeTimer = setTimeout(() => el.classList.add("moyeo-splash-hide"), wait);
    const removeTimer = setTimeout(() => {
      el.parentNode?.removeChild(el);
    }, wait + 420);

    return () => {
      clearTimeout(fadeTimer);
      clearTimeout(removeTimer);
    };
  }, []);

  return null;
}
