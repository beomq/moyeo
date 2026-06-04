const cacheName = "trip-compass-view-v2";
const shellRoutes = ["/", "/trips", "/manifest.webmanifest"];

self.addEventListener("install", (event) => {
  // 새 서비스 워커를 즉시 대기 단계에서 활성화 단계로 넘긴다.
  self.skipWaiting();
  event.waitUntil(caches.open(cacheName).then((cache) => cache.addAll(shellRoutes)));
});

self.addEventListener("activate", (event) => {
  event.waitUntil(
    (async () => {
      // 이전 버전 캐시를 모두 제거해 stale manifest·shell이 남지 않도록 한다.
      const keys = await caches.keys();
      await Promise.all(keys.filter((key) => key !== cacheName).map((key) => caches.delete(key)));
      await self.clients.claim();
    })()
  );
});

self.addEventListener("fetch", (event) => {
  if (event.request.method !== "GET") return;

  const url = new URL(event.request.url);
  // Next.js HMR, Turbopack, API routes, or browser extensions should bypass service worker cache
  if (
    url.pathname.startsWith("/_next") ||
    url.pathname.includes("webpack") ||
    url.pathname.includes("turbopack") ||
    url.pathname.startsWith("/api/") ||
    url.pathname.startsWith("/auth") ||
    url.pathname.startsWith("/chrome-extension") ||
    url.searchParams.has("ts")
  ) {
    return;
  }

  // 네트워크 우선: 항상 최신 콘텐츠를 받고, 오프라인 등 실패 시에만 캐시로 폴백한다.
  event.respondWith(
    (async () => {
      try {
        const response = await fetch(event.request);
        const cache = await caches.open(cacheName);
        cache.put(event.request, response.clone());
        return response;
      } catch {
        const cached = await caches.match(event.request);
        if (cached) return cached;
        throw new Error("network and cache both unavailable");
      }
    })()
  );
});

self.addEventListener("push", (event) => {
  if (!event.data) return;

  try {
    const data = event.data.json();
    const options = {
      body: data.body || "",
      icon: data.icon || "/login_logo.png",
      badge: "/login_logo.png",
      data: data.data || {},
      vibrate: [100, 50, 100],
    };

    event.waitUntil(
      self.registration.showNotification(data.title || "모여행 알림", options)
    );
  } catch (err) {
    console.error("Error parsing push notification data:", err);
    const text = event.data.text();
    event.waitUntil(
      self.registration.showNotification("모여행 알림", {
        body: text,
        icon: "/login_logo.png",
        badge: "/login_logo.png",
      })
    );
  }
});

self.addEventListener("notificationclick", (event) => {
  event.notification.close();
  const clickUrl = event.notification.data?.url || "/trips";

  event.waitUntil(
    clients.matchAll({ type: "window", includeUncontrolled: true }).then((clientList) => {
      for (const client of clientList) {
        if (client.url.includes(self.location.origin) && "focus" in client) {
          return client.focus().then(() => {
            if ("navigate" in client) {
              return client.navigate(clickUrl);
            }
          });
        }
      }
      if (clients.openWindow) {
        return clients.openWindow(clickUrl);
      }
    })
  );
});
