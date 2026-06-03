const cacheName = "trip-compass-view-v1";
const shellRoutes = ["/", "/trips", "/manifest.webmanifest"];

self.addEventListener("install", (event) => {
  event.waitUntil(caches.open(cacheName).then((cache) => cache.addAll(shellRoutes)));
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
    url.pathname.startsWith("/chrome-extension") ||
    url.searchParams.has("ts")
  ) {
    return;
  }

  event.respondWith(caches.match(event.request).then((cached) => cached ?? fetch(event.request)));
});
