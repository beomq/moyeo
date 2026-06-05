"use client";

import { useEffect, useState } from "react";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";

export function InAppBrowserBarrier() {
  const [showBarrier, setShowBarrier] = useState(false);
  const [copied, setCopied] = useState(false);
  const [isIos, setIsIos] = useState(false);

  useEffect(() => {
    const userAgent = navigator.userAgent || navigator.vendor || (window as any).opera;
    const isKakaoTalk = /KAKAOTALK/i.test(userAgent);
    const isMobile = /iPhone|iPad|iPod|Android/i.test(userAgent);

    if (!isKakaoTalk || !isMobile) return;

    const iosDevice = /iPhone|iPad|iPod/i.test(userAgent);
    setIsIos(iosDevice);

    // Kakao OAuth 완료 후 KakaoTalk 웹뷰로 돌아온 경우 세션이 이미 존재.
    // 세션이 있으면 로그인된 상태이므로 배리어를 띄우지 않는다.
    const supabase = createSupabaseBrowserClient();
    if (supabase) {
      supabase.auth.getSession().then(({ data }) => {
        if (!data.session) setShowBarrier(true);
      });
    } else {
      setShowBarrier(true);
    }
  }, []);

  const handleCopyLink = async () => {
    try {
      await navigator.clipboard.writeText(window.location.href);
      setCopied(true);
      setTimeout(() => setCopied(false), 2000);
    } catch (err) {
      // 클립보드 API 실패 시 fallback 복사
      const textarea = document.createElement("textarea");
      textarea.value = window.location.href;
      document.body.appendChild(textarea);
      textarea.select();
      try {
        document.execCommand("copy");
        setCopied(true);
        setTimeout(() => setCopied(false), 2000);
      } catch (e) {
        console.error("링크 복사 실패:", e);
      }
      document.body.removeChild(textarea);
    }
  };

  if (!showBarrier) return null;

  return (
    <div style={{
      position: "fixed",
      inset: 0,
      backgroundColor: "rgba(18, 18, 18, 0.95)",
      backdropFilter: "blur(12px)",
      zIndex: 99999,
      display: "flex",
      flexDirection: "column",
      alignItems: "center",
      justifyContent: "center",
      padding: "24px",
      color: "#ffffff",
      fontFamily: "system-ui, -apple-system, sans-serif"
    }}>
      <div style={{
        maxWidth: "360px",
        width: "100%",
        textAlign: "center",
        display: "flex",
        flexDirection: "column",
        alignItems: "center"
      }}>
        {/* Dynamic Icon based on OS */}
        <div style={{
          width: "80px",
          height: "80px",
          borderRadius: "40px",
          background: isIos ? "linear-gradient(135deg, #00c6ff, #0072ff)" : "linear-gradient(135deg, #f5f7fa, #c3cfe2)",
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          boxShadow: isIos ? "0 0 30px rgba(0, 114, 255, 0.4)" : "0 0 30px rgba(255, 255, 255, 0.2)",
          marginBottom: "28px",
          position: "relative"
        }}>
          <i className={isIos ? "fa-solid fa-compass" : "fa-solid fa-globe"} style={{ fontSize: "40px", color: isIos ? "#ffffff" : "#1f2937" }}></i>
        </div>

        <h2 style={{ fontSize: "22px", fontWeight: 800, marginBottom: "12px", color: "#ffffff" }}>
          {isIos ? "Safari 브라우저로 이동" : "기본 브라우저로 이동"}
        </h2>
        
        <p style={{
          fontSize: "14px",
          lineHeight: "1.6",
          color: "rgba(255, 255, 255, 0.7)",
          marginBottom: "32px",
          wordBreak: "keep-all"
        }}>
          카카오톡 인앱 브라우저에서는 소셜 로그인 및 지도 공유가 원활하지 않습니다. 외부 정식 브라우저로 이동해 주세요.
        </p>

        {/* Step-by-Step Guide Panel */}
        <div style={{
          width: "100%",
          backgroundColor: "rgba(255, 255, 255, 0.05)",
          borderRadius: "20px",
          padding: "20px",
          border: "1px solid rgba(255, 255, 255, 0.1)",
          textAlign: "left",
          marginBottom: "32px",
          boxSizing: "border-box"
        }}>
          <h3 style={{ fontSize: "14px", fontWeight: 700, color: "#fedc56", marginBottom: "14px", display: "flex", alignItems: "center", gap: "6px" }}>
            <i className="fa-solid fa-circle-info"></i> 외부 브라우저로 여는 방법
          </h3>
          
          <div style={{ display: "flex", flexDirection: "column", gap: "16px" }}>
            <div style={{ display: "flex", alignItems: "flex-start", gap: "12px" }}>
              <div style={{
                width: "22px",
                height: "22px",
                borderRadius: "11px",
                backgroundColor: "rgba(255, 255, 255, 0.15)",
                display: "flex",
                alignItems: "center",
                justifyContent: "center",
                fontSize: "12px",
                fontWeight: 700,
                flexShrink: 0
              }}>1</div>
              <p style={{ fontSize: "13px", lineHeight: "1.4", margin: 0, color: "rgba(255, 255, 255, 0.9)" }}>
                {isIos 
                  ? "우측 하단의 삼점 버튼 (...) 또는 공유 버튼을 클릭합니다." 
                  : "우측 상단의 더보기(세로 점 3개 ⋮) 버튼을 클릭합니다."}
              </p>
            </div>
            
            <div style={{ display: "flex", alignItems: "flex-start", gap: "12px" }}>
              <div style={{
                width: "22px",
                height: "22px",
                borderRadius: "11px",
                backgroundColor: "rgba(255, 255, 255, 0.15)",
                display: "flex",
                alignItems: "center",
                justifyContent: "center",
                fontSize: "12px",
                fontWeight: 700,
                flexShrink: 0
              }}>2</div>
              <p style={{ fontSize: "13px", lineHeight: "1.4", margin: 0, color: "rgba(255, 255, 255, 0.9)", wordBreak: "keep-all" }}>
                {isIos ? (
                  <strong>&apos;다른 브라우저로 열기&apos;</strong>
                ) : (
                  <>
                    <strong>&apos;다른 브라우저로 열기&apos;</strong> 또는 <strong>&apos;브라우저로 열기&apos;</strong>
                  </>
                )}
                를 선택하여 브라우저로 접속합니다.
              </p>
            </div>
          </div>
        </div>

        {/* Copy Link Button */}
        <button 
          onClick={handleCopyLink}
          style={{
            width: "100%",
            height: "52px",
            borderRadius: "16px",
            border: "none",
            backgroundColor: copied ? "#10b981" : "rgba(255, 255, 255, 0.15)",
            color: "#ffffff",
            fontSize: "15px",
            fontWeight: 700,
            cursor: "pointer",
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            gap: "8px",
            transition: "all 0.2s ease"
          }}
        >
          <i className={copied ? "fa-solid fa-circle-check" : "fa-solid fa-link"}></i>
          {copied ? "주소가 복사되었습니다!" : "링크 주소 복사하기"}
        </button>

        {copied && (
          <p style={{ fontSize: "12px", color: "#10b981", marginTop: "8px", margin: 0 }}>
            복사된 주소를 외부 브라우저(Safari, Chrome 등)에 직접 붙여넣어 접속할 수도 있습니다.
          </p>
        )}
      </div>
    </div>
  );
}
