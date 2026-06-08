import type { Metadata, Viewport } from "next";
import { ServiceWorkerRegistrar } from "@/components/ServiceWorkerRegistrar";
import { PwaInstallPrompt } from "@/components/PwaInstallPrompt";
import { InAppBrowserBarrier } from "@/components/InAppBrowserBarrier";
import { NotificationPermissionPrompt } from "@/components/NotificationPermissionPrompt";
import { SplashController } from "@/components/SplashController";
import { QueryProvider } from "@/providers/QueryProvider";
import "./globals.css";

export const metadata: Metadata = {
  title: "모여행 - moyeo",
  description: "여행별 일정, 장소, 경비, 사진을 초대 멤버와 함께 관리하는 PWA",
  manifest: "/manifest.webmanifest",
  openGraph: {
    title: "모여행 - moyeo",
    description: "우리 여행, moyeo에 모아두자 — 함께 떠나는 여행 기록",
    url: "https://moyeo.vercel.app",
    siteName: "moyeo",
    images: [
      {
        url: "/banner.png",
        width: 1200,
        height: 630,
        alt: "moyeo — 우리 여행, 함께 모아두자"
      }
    ],
    locale: "ko_KR",
    type: "website"
  },
  twitter: {
    card: "summary_large_image",
    title: "모여행 - moyeo",
    description: "우리 여행, moyeo에 모아두자 — 함께 떠나는 여행 기록",
    images: ["/banner.png"]
  }
};

export const viewport: Viewport = {
  width: "device-width",
  initialScale: 1,
  maximumScale: 1,
  userScalable: false,
  themeColor: "#f4efe4"
};

type RootLayoutProps = {
  readonly children: React.ReactNode;
};

export default function RootLayout({ children }: RootLayoutProps) {
  return (
    <html lang="ko">
      <head>
        <link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css" />
      </head>
      <body>
        {/* PWA 스플래시 — standalone 모드에서 첫 HTML 페인트부터 즉시 표시 (검은 화면 방지) */}
        <div id="moyeo-splash" aria-hidden="true">
          <img src="/moyeo_logo.png" alt="" width={96} height={96} />
          <div className="moyeo-splash-text">모여행</div>
        </div>
        <script
          dangerouslySetInnerHTML={{
            __html: `(function(){
              var s = document.getElementById('moyeo-splash');
              if (!s) return;
              var standalone = window.matchMedia('(display-mode: standalone)').matches || window.navigator.standalone === true;
              if (!standalone) { s.parentNode && s.parentNode.removeChild(s); return; }
              if (window.navigator.standalone === true) { s.style.display = 'flex'; }
              window.__moyeoSplashStart = Date.now();
              // 안전장치: 마운트가 비정상적으로 지연돼도 6초 후 강제 제거
              setTimeout(function(){
                if (!s.parentNode) return;
                s.classList.add('moyeo-splash-hide');
                setTimeout(function(){ s.parentNode && s.parentNode.removeChild(s); }, 420);
              }, 6000);
            })();`
          }}
        />
        <div className="mobile-frame">
          <NotificationPermissionPrompt />
          <InAppBrowserBarrier />
          <ServiceWorkerRegistrar />
          <PwaInstallPrompt />
          <QueryProvider>{children}</QueryProvider>
          <SplashController />
        </div>
        <script
          dangerouslySetInnerHTML={{
            __html: `
              // Pinch-zoom prevention
              document.addEventListener('touchstart', function (event) {
                if (event.touches.length > 1) {
                  event.preventDefault();
                }
              }, { passive: false });

              // Double-tap zoom prevention
              var lastTouchEnd = 0;
              document.addEventListener('touchend', function (event) {
                var now = new Date().getTime();
                if (now - lastTouchEnd <= 300) {
                  event.preventDefault();
                }
                lastTouchEnd = now;
              }, { passive: false });
            `
          }}
        />
      </body>
    </html>
  );
}

