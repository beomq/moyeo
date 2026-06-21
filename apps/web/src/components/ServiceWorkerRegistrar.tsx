"use client";

import { useEffect } from "react";

export function ServiceWorkerRegistrar() {
  useEffect(() => {
    if (!("serviceWorker" in navigator)) {
      return;
    }

    // 개발 환경에서는 서비스 워커를 등록하지 않고 기존 등록된 서비스 워커를 제거하여 HMR 청크 캐시 충돌을 방지합니다.
    if (process.env.NODE_ENV === "development") {
      navigator.serviceWorker.getRegistrations().then((registrations) => {
        for (const registration of registrations) {
          registration.unregister().then((success) => {
            if (success) {
              console.log("Development mode: Unregistered active service worker successfully.");
            }
          });
        }
      });
      return;
    }

    const registerServiceWorker = async () => {
      await navigator.serviceWorker.register("/sw.js");
    };
    registerServiceWorker().catch((error: unknown) => {
      if (error instanceof Error) {
        console.warn(`Service worker registration failed: ${error.message}`);
        return;
      }
      throw error;
    });
  }, []);

  return null;
}
