"use client";

import { useEffect } from "react";

type CustomDialogProps = {
  isOpen: boolean;
  type: "alert" | "confirm" | "success" | "error";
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
          width: "52px",
          height: "52px",
          borderRadius: "16px",
          backgroundColor:
            type === "success" ? "rgba(74, 222, 128, 0.15)" :
            type === "error" ? "rgba(239, 68, 68, 0.12)" :
            type === "confirm" ? "var(--accent-subtle)" :
            "var(--secondary-subtle)",
          color:
            type === "success" ? "#22c55e" :
            type === "error" ? "#ef4444" :
            type === "confirm" ? "var(--accent)" :
            "var(--secondary)",
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          fontSize: "22px",
          margin: "0 auto 16px"
        }}>
          <i className={
            type === "success" ? "fa-solid fa-bell" :
            type === "error" ? "fa-solid fa-circle-exclamation" :
            type === "confirm" ? "fa-solid fa-circle-question" :
            "fa-solid fa-circle-check"
          }></i>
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
              backgroundColor:
                type === "success" ? "#22c55e" :
                type === "error" ? "#ef4444" :
                type === "confirm" ? "var(--accent)" :
                "var(--secondary)",
              color: "#fff",
              fontSize: "14px",
              fontWeight: 700,
              boxShadow:
                type === "success" ? "0 4px 12px rgba(34,197,94,0.25)" :
                type === "error" ? "0 4px 12px rgba(239,68,68,0.2)" :
                type === "confirm" ? "0 4px 12px rgba(44, 107, 247, 0.15)" :
                "0 4px 12px rgba(74, 222, 128, 0.15)"
            }}
          >
            {confirmLabel}
          </button>
        </div>
      </div>
    </div>
  );
}
