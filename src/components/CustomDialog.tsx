"use client";

import { useEffect } from "react";

type CustomDialogProps = {
  isOpen: boolean;
  type: "alert" | "confirm";
  title: string;
  message: string;
  confirmLabel?: string;
  cancelLabel?: string;
  onConfirm: () => void;
  onCancel?: (() => void) | undefined;
};

export function CustomDialog({
  isOpen,
  type,
  title,
  message,
  confirmLabel = "확인",
  cancelLabel = "취소",
  onConfirm,
  onCancel
}: CustomDialogProps) {
  useEffect(() => {
    if (isOpen) {
      document.body.style.overflow = "hidden";
    } else {
      document.body.style.overflow = "unset";
    }
    return () => {
      document.body.style.overflow = "unset";
    };
  }, [isOpen]);

  if (!isOpen) return null;

  return (
    <div style={{
      position: "fixed",
      inset: 0,
      backgroundColor: "rgba(0, 0, 0, 0.4)",
      backdropFilter: "blur(6px)",
      zIndex: 9999,
      display: "flex",
      alignItems: "center",
      justifyContent: "center",
      padding: "24px"
    }} onClick={onCancel || onConfirm}>
      <div 
        style={{
          background: "var(--surface)",
          width: "100%",
          maxWidth: "320px",
          borderRadius: "24px",
          padding: "24px",
          boxShadow: "0 20px 40px rgba(0,0,0,0.15)",
          textAlign: "center",
          border: "1px solid var(--border)",
          animation: "dialogAppear 0.25s cubic-bezier(0.34, 1.56, 0.64, 1)"
        }}
        onClick={(e) => e.stopPropagation()}
      >
        {/* Style block for animations */}
        <style dangerouslySetInnerHTML={{__html: `
          @keyframes dialogAppear {
            from { transform: scale(0.9) translateY(10px); opacity: 0; }
            to { transform: scale(1) translateY(0); opacity: 1; }
          }
        `}} />

        <div style={{
          width: "48px",
          height: "48px",
          borderRadius: "16px",
          backgroundColor: type === "confirm" ? "var(--accent-subtle)" : "var(--secondary-subtle)",
          color: type === "confirm" ? "var(--accent)" : "var(--secondary)",
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          fontSize: "20px",
          margin: "0 auto 16px"
        }}>
          <i className={type === "confirm" ? "fa-solid fa-circle-question" : "fa-solid fa-circle-check"}></i>
        </div>

        <h3 style={{ fontSize: "16px", fontWeight: 800, marginBottom: "8px", color: "var(--fg)" }}>
          {title}
        </h3>
        
        <p style={{ fontSize: "13px", color: "var(--muted)", lineHeight: 1.5, marginBottom: "20px", whiteSpace: "pre-wrap" }}>
          {message}
        </p>

        <div style={{ display: "flex", gap: "10px" }}>
          {type === "confirm" && onCancel && (
            <button 
              onClick={onCancel}
              style={{
                flex: 1,
                padding: "12px",
                borderRadius: "12px",
                backgroundColor: "var(--bg)",
                border: "1px solid var(--border)",
                color: "var(--fg)",
                fontSize: "14px",
                fontWeight: 700
              }}
            >
              {cancelLabel}
            </button>
          )}
          <button 
            onClick={onConfirm}
            style={{
              flex: 1,
              padding: "12px",
              borderRadius: "12px",
              backgroundColor: type === "confirm" ? "var(--accent)" : "var(--secondary)",
              color: "#fff",
              fontSize: "14px",
              fontWeight: 700,
              boxShadow: type === "confirm" 
                ? "0 4px 12px oklch(65% 0.18 240 / 0.15)" 
                : "0 4px 12px oklch(75% 0.15 150 / 0.15)"
            }}
          >
            {confirmLabel}
          </button>
        </div>
      </div>
    </div>
  );
}
