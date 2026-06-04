"use client";

import { useEffect, useState } from "react";

export function PwaInstallPrompt() {
  const [isVisible, setIsVisible] = useState(false);
  const [activeTab, setActiveTab] = useState<"ios" | "android">("ios");
  const [deferredPrompt, setDeferredPrompt] = useState<any>(null);

  useEffect(() => {
    // 1. Standalone 모드 여부 확인 (이미 설치되어 앱 모드로 실행 중인지)
    const isStandalone = window.matchMedia("(display-mode: standalone)").matches 
      || (navigator as any).standalone === true;
    
    // 2. 모바일 디바이스 여부 확인
    const isMobile = /Android|webOS|iPhone|iPad|iPod|BlackBerry|IEMobile|Opera Mini/i.test(
      navigator.userAgent
    );

    // 3. 로컬스토리지에 만료일 확인 (보지 않기 설정)
    const dismissUntil = localStorage.getItem("pwa-prompt-dismissed-until");
    const isDismissed = dismissUntil && new Date().getTime() < Number(dismissUntil);

    let timer: any = null;
    if (isMobile && !isStandalone && !isDismissed) {
      // 기기에 따른 기본 탭 자동 감지 설정
      const isIos = /iPhone|iPad|iPod/i.test(navigator.userAgent);
      setActiveTab(isIos ? "ios" : "android");
      
      // 사용자 경험을 위해 진입 후 2.5초 지연 노출
      timer = setTimeout(() => {
        setIsVisible(true);
      }, 2500);
    }

    return () => {
      if (timer !== null) {
        clearTimeout(timer);
      }
    };
  }, []);

  useEffect(() => {
    // Android Chrome용 자동 설치 이벤트 리스닝
    const handleBeforeInstallPrompt = (e: Event) => {
      e.preventDefault();
      setDeferredPrompt(e);
    };

    window.addEventListener("beforeinstallprompt", handleBeforeInstallPrompt);
    return () => {
      window.removeEventListener("beforeinstallprompt", handleBeforeInstallPrompt);
    };
  }, []);

  const handleInstallClick = async () => {
    if (!deferredPrompt) return;
    deferredPrompt.prompt();
    const { outcome } = await deferredPrompt.userChoice;
    if (outcome === "accepted") {
      setDeferredPrompt(null);
      setIsVisible(false);
    }
  };

  const handleDismiss = (days: number) => {
    const expireTime = new Date().getTime() + days * 24 * 60 * 60 * 1000;
    localStorage.setItem("pwa-prompt-dismissed-until", String(expireTime));
    setIsVisible(false);
  };

  if (!isVisible) return null;

  return (
    <>
      <style dangerouslySetInnerHTML={{ __html: `
        .pwa-overlay {
          position: fixed;
          inset: 0;
          background-color: rgba(0, 0, 0, 0.4);
          backdrop-filter: blur(8px);
          z-index: 9999;
          display: flex;
          align-items: flex-end;
          justify-content: center;
          animation: fadeIn 0.3s ease;
        }
        .pwa-sheet {
          background: var(--bg);
          width: 100%;
          max-width: var(--mobile-width, 430px);
          border-top-left-radius: 28px;
          border-top-right-radius: 28px;
          padding: 24px 20px 40px;
          box-shadow: 0 -10px 40px rgba(0, 0, 0, 0.2);
          transform: translateY(0);
          animation: slideUp 0.35s cubic-bezier(0.16, 1, 0.3, 1);
          color: var(--fg);
          position: relative;
          box-sizing: border-box;
        }
        .pwa-drag-handle {
          width: 36px;
          height: 5px;
          background: var(--border);
          border-radius: 999px;
          margin: 0 auto 18px;
        }
        .pwa-header {
          text-align: center;
          margin-bottom: 22px;
        }
        .pwa-icon-wrapper {
          width: 62px;
          height: 62px;
          border-radius: 18px;
          background: white;
          box-shadow: var(--shadow-md);
          margin: 0 auto 12px;
          display: flex;
          align-items: center;
          justify-content: center;
          border: 1px solid rgba(0,0,0,0.04);
          overflow: hidden;
        }
        .pwa-icon-wrapper img {
          width: 100%;
          height: 100%;
          object-fit: cover;
        }
        .pwa-title {
          font-size: 18px;
          font-weight: 900;
          letter-spacing: -0.03em;
        }
        .pwa-subtitle {
          font-size: 13px;
          color: var(--muted);
          margin-top: 5px;
          line-height: 1.45;
        }
        .pwa-tabs {
          display: flex;
          background: var(--accent-subtle);
          padding: 4px;
          border-radius: 12px;
          margin-bottom: 20px;
        }
        .pwa-tab-btn {
          flex: 1;
          padding: 10px;
          border-radius: 8px;
          font-size: 13px;
          font-weight: 700;
          border: none;
          background: transparent;
          color: var(--muted);
          cursor: pointer;
          transition: all 0.2s ease;
          display: flex;
          align-items: center;
          justify-content: center;
          gap: 6px;
        }
        .pwa-tab-btn.active {
          background: var(--surface);
          color: var(--accent);
          box-shadow: var(--shadow-sm);
        }
        .pwa-instant-install {
          background: linear-gradient(135deg, var(--accent) 0%, #254ec4 100%);
          color: var(--accent-fg);
          padding: 14px;
          border-radius: 14px;
          font-weight: 800;
          font-size: 14.5px;
          width: 100%;
          border: none;
          cursor: pointer;
          display: flex;
          align-items: center;
          justify-content: center;
          gap: 8px;
          margin-bottom: 16px;
          box-shadow: 0 8px 24px rgba(59, 98, 217, 0.25);
          animation: pulse 2.5s infinite;
        }
        .pwa-steps {
          display: flex;
          flex-direction: column;
          gap: 16px;
          background: var(--surface);
          border: 1px solid var(--border);
          border-radius: 20px;
          padding: 20px 16px;
          margin-bottom: 22px;
        }
        .pwa-step-item {
          display: flex;
          align-items: center;
          gap: 14px;
        }
        .pwa-step-num {
          width: 24px;
          height: 24px;
          border-radius: 50%;
          background: var(--accent-subtle);
          color: var(--accent);
          font-size: 12px;
          font-weight: 800;
          display: flex;
          align-items: center;
          justify-content: center;
          flex-shrink: 0;
        }
        .pwa-step-icon {
          width: 38px;
          height: 38px;
          border-radius: 10px;
          background: var(--bg);
          border: 1px solid var(--border);
          display: flex;
          align-items: center;
          justify-content: center;
          font-size: 16px;
          color: var(--fg);
          flex-shrink: 0;
        }
        .pwa-step-text {
          font-size: 13.5px;
          line-height: 1.5;
        }
        .pwa-step-text strong {
          color: var(--accent);
        }
        .pwa-footer {
          display: flex;
          justify-content: space-around;
          align-items: center;
          border-top: 1px solid var(--border);
          padding-top: 16px;
        }
        .pwa-dismiss-btn {
          font-size: 12px;
          font-weight: 700;
          color: var(--muted);
          background: transparent;
          border: none;
          cursor: pointer;
          padding: 8px 16px;
          border-radius: 8px;
          transition: background 0.2s ease;
        }
        .pwa-dismiss-btn:hover {
          background: var(--accent-subtle);
          color: var(--accent);
        }
        .pwa-close-x {
          position: absolute;
          top: 24px;
          right: 20px;
          font-size: 20px;
          color: var(--muted);
          background: transparent;
          border: none;
          cursor: pointer;
          width: 32px;
          height: 32px;
          display: flex;
          align-items: center;
          justify-content: center;
        }

        @keyframes fadeIn {
          from { opacity: 0; }
          to { opacity: 1; }
        }
        @keyframes slideUp {
          from { transform: translateY(100%); }
          to { transform: translateY(0); }
        }
        @keyframes pulse {
          0% { transform: scale(1); }
          50% { transform: scale(1.015); }
          100% { transform: scale(1); }
        }
      ` }} />
      <div className="pwa-overlay" onClick={() => setIsVisible(false)}>
        <div className="pwa-sheet" onClick={(e) => e.stopPropagation()}>
          <div className="pwa-drag-handle" />
          <button className="pwa-close-x" onClick={() => setIsVisible(false)} aria-label="닫기">
            <i className="fa-solid fa-xmark"></i>
          </button>
          
          <div className="pwa-header">
            <div className="pwa-icon-wrapper">
              <img src="/login_logo.png" alt="모여행 로고" />
            </div>
            <h3 className="pwa-title">모여행 앱으로 편리하게</h3>
            <p className="pwa-subtitle">
              바탕화면에 추가하면 브라우저 주소창 없이<br />
              전체 화면으로 시원하고 빠르게 이용할 수 있어요.
            </p>
          </div>

          <div className="pwa-tabs">
            <button 
              className={`pwa-tab-btn ${activeTab === "ios" ? "active" : ""}`}
              onClick={() => setActiveTab("ios")}
            >
              <i className="fa-brands fa-apple"></i> iPhone 가이드
            </button>
            <button 
              className={`pwa-tab-btn ${activeTab === "android" ? "active" : ""}`}
              onClick={() => setActiveTab("android")}
            >
              <i className="fa-brands fa-android"></i> Android 가이드
            </button>
          </div>

          {/* 원터치 설치 대화상자 트리거 (조건 충족 시 노출) */}
          {activeTab === "android" && deferredPrompt && (
            <button className="pwa-instant-install" onClick={handleInstallClick}>
              <i className="fa-solid fa-bolt"></i> ⚡ 1초 만에 앱 설치하기
            </button>
          )}

          {activeTab === "ios" ? (
            <div className="pwa-steps">
              <div className="pwa-step-item">
                <div className="pwa-step-num">1</div>
                <div className="pwa-step-icon">
                  <i className="fa-solid fa-arrow-up-from-bracket" style={{ color: "var(--accent)" }}></i>
                </div>
                <div className="pwa-step-text">
                  Safari 브라우저 하단 툴바의 <strong>공유(내보내기)</strong> 버튼을 누릅니다.
                </div>
              </div>
              <div className="pwa-step-item">
                <div className="pwa-step-num">2</div>
                <div className="pwa-step-icon">
                  <i className="fa-regular fa-square-plus"></i>
                </div>
                <div className="pwa-step-text">
                  메뉴 리스트를 스크롤하여 <strong>'홈 화면에 추가'</strong> 항목을 찾아서 누릅니다.
                </div>
              </div>
              <div className="pwa-step-item">
                <div className="pwa-step-num">3</div>
                <div className="pwa-step-icon">
                  <span style={{ fontSize: "12px", fontWeight: 800, color: "var(--accent)" }}>추가</span>
                </div>
                <div className="pwa-step-text">
                  우측 상단의 <strong>'추가'</strong> 버튼을 누르면 바탕화면에 설치가 완료됩니다!
                </div>
              </div>
            </div>
          ) : (
            <div className="pwa-steps">
              <div className="pwa-step-item">
                <div className="pwa-step-num">1</div>
                <div className="pwa-step-icon">
                  <i className="fa-solid fa-ellipsis-vertical"></i>
                </div>
                <div className="pwa-step-text">
                  Chrome 브라우저 우측 상단의 <strong>더보기 (점 3개)</strong> 메뉴를 누릅니다.
                </div>
              </div>
              <div className="pwa-step-item">
                <div className="pwa-step-num">2</div>
                <div className="pwa-step-icon">
                  <i className="fa-solid fa-download"></i>
                </div>
                <div className="pwa-step-text">
                  메뉴에서 <strong>'앱 설치'</strong> 또는 <strong>'홈 화면에 추가'</strong>를 누릅니다.
                </div>
              </div>
              <div className="pwa-step-item">
                <div className="pwa-step-num">3</div>
                <div className="pwa-step-icon">
                  <i className="fa-solid fa-circle-check" style={{ color: "var(--secondary)" }}></i>
                </div>
                <div className="pwa-step-text">
                  화면에 나타난 팝업에서 <strong>'설치'</strong> 또는 <strong>'추가'</strong>를 눌러 완료합니다!
                </div>
              </div>
            </div>
          )}

          <div className="pwa-footer">
            <button className="pwa-dismiss-btn" onClick={() => handleDismiss(1)}>
              오늘 하루 보지 않기
            </button>
            <button className="pwa-dismiss-btn" onClick={() => handleDismiss(7)}>
              7일간 보지 않기
            </button>
          </div>
        </div>
      </div>
    </>
  );
}
