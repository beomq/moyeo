import type { Metadata, Viewport } from "next";
import { ServiceWorkerRegistrar } from "@/components/ServiceWorkerRegistrar";
import { PwaInstallPrompt } from "@/components/PwaInstallPrompt";
import { InAppBrowserBarrier } from "@/components/InAppBrowserBarrier";
import { NotificationPermissionPrompt } from "@/components/NotificationPermissionPrompt";
import { QueryProvider } from "@/providers/QueryProvider";
import { getAuthenticatedViewerId } from "@/data/tripRepository";
import "./globals.css";

export const dynamic = "force-dynamic";
export const revalidate = 0;
export const fetchCache = "force-no-store";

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

export default async function RootLayout({ children }: RootLayoutProps) {
  const viewerId = await getAuthenticatedViewerId();
  return (
    <html lang="ko">
      <head>
        <link rel="stylesheet" href="https://cdnjs.cloudflare.com/ajax/libs/font-awesome/6.5.1/css/all.min.css" />
      </head>
      <body>
        <div className="mobile-frame">
          <NotificationPermissionPrompt />
          <InAppBrowserBarrier />
          <ServiceWorkerRegistrar />
          <PwaInstallPrompt />
          <QueryProvider initialViewerId={viewerId}>{children}</QueryProvider>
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
