"use client";

import { useState, useRef, useEffect } from "react";

type Option = {
  readonly value: string;
  readonly label: string;
};

type CustomSelectProps = {
  readonly name?: string;
  readonly value: string;
  readonly onChange: (value: string) => void;
  readonly options: readonly Option[];
  readonly placeholder?: string;
  readonly disabled?: boolean;
  readonly style?: React.CSSProperties;
  readonly className?: string;
};

export function CustomSelect({
  name,
  value,
  onChange,
  options,
  placeholder = "선택해 주세요",
  disabled = false,
  style,
  className
}: CustomSelectProps) {
  const [isOpen, setIsOpen] = useState(false);
  const containerRef = useRef<HTMLDivElement>(null);

  // Find currently selected option
  const selectedOption = options.find((opt) => opt.value === value);

  // Close when clicking outside
  useEffect(() => {
    function handleClickOutside(event: MouseEvent | TouchEvent) {
      if (containerRef.current && !containerRef.current.contains(event.target as Node)) {
        setIsOpen(false);
      }
    }
    document.addEventListener("mousedown", handleClickOutside);
    document.addEventListener("touchstart", handleClickOutside);
    return () => {
      document.removeEventListener("mousedown", handleClickOutside);
      document.removeEventListener("touchstart", handleClickOutside);
    };
  }, []);

  function handleToggle() {
    if (disabled) return;
    setIsOpen(!isOpen);
  }

  function handleSelect(optionValue: string) {
    onChange(optionValue);
    setIsOpen(false);
  }

  return (
    <div
      ref={containerRef}
      className={`custom-select-container ${className || ""}`}
      style={{
        position: "relative",
        width: "100%",
        fontFamily: "inherit",
        userSelect: "none",
        ...style
      }}
    >
      {/* Actual value for HTML Form submissions */}
      {name && <input type="hidden" name={name} value={value} />}

      {/* Dropdown Header/Trigger */}
      <div
        onClick={handleToggle}
        style={{
          display: "flex",
          alignItems: "center",
          justifyContent: "space-between",
          width: "100%",
          padding: "13px 16px",
          borderRadius: "14px",
          border: isOpen ? "1px solid var(--accent)" : "1px solid var(--border)",
          background: disabled ? "var(--bg)" : "var(--surface)",
          color: selectedOption ? "var(--fg)" : "var(--muted)",
          cursor: disabled ? "not-allowed" : "pointer",
          fontSize: "14px",
          fontWeight: 600,
          boxShadow: isOpen ? "0 0 0 3px var(--accent-subtle)" : "var(--shadow-sm)",
          transition: "all 0.2s ease-in-out",
          boxSizing: "border-box"
        }}
      >
        <span style={{ overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>
          {selectedOption ? selectedOption.label : placeholder}
        </span>
        <i
          className="fa-solid fa-chevron-down"
          style={{
            fontSize: "12px",
            color: "var(--muted)",
            transform: isOpen ? "rotate(180deg)" : "none",
            transition: "transform 0.2s ease",
            marginLeft: "8px"
          }}
        ></i>
      </div>

      {/* Dropdown Options List */}
      {isOpen && (
        <div
          style={{
            position: "absolute",
            top: "calc(100% + 6px)",
            left: 0,
            right: 0,
            background: "var(--surface)",
            border: "1px solid var(--border)",
            borderRadius: "16px",
            boxShadow: "0 10px 25px rgba(0, 0, 0, 0.12)",
            zIndex: 1000,
            maxHeight: "220px",
            overflowY: "auto",
            animation: "selectDropdownAppear 0.15s cubic-bezier(0.16, 1, 0.3, 1)",
            padding: "6px"
          }}
        >
          <style dangerouslySetInnerHTML={{__html: `
            @keyframes selectDropdownAppear {
              from { transform: translateY(-4px); opacity: 0; }
              to { transform: translateY(0); opacity: 1; }
            }
          `}} />
          
          {options.length === 0 ? (
            <div style={{ padding: "12px 16px", color: "var(--muted)", fontSize: "13px", textAlign: "center" }}>
              선택 가능한 옵션이 없습니다
            </div>
          ) : (
            options.map((option) => {
              const isSelected = option.value === value;
              return (
                <div
                  key={option.value}
                  onClick={() => handleSelect(option.value)}
                  style={{
                    padding: "10px 14px",
                    borderRadius: "10px",
                    cursor: "pointer",
                    fontSize: "13px",
                    fontWeight: isSelected ? 700 : 500,
                    color: isSelected ? "var(--accent)" : "var(--fg)",
                    backgroundColor: isSelected ? "var(--accent-subtle)" : "transparent",
                    transition: "all 0.15s ease",
                    display: "flex",
                    alignItems: "center",
                    justifyContent: "space-between",
                    marginBottom: "2px"
                  }}
                  onMouseEnter={(e) => {
                    if (!isSelected) {
                      e.currentTarget.style.backgroundColor = "var(--bg)";
                    }
                  }}
                  onMouseLeave={(e) => {
                    if (!isSelected) {
                      e.currentTarget.style.backgroundColor = "transparent";
                    }
                  }}
                >
                  <span style={{ overflow: "hidden", textOverflow: "ellipsis", whiteSpace: "nowrap" }}>
                    {option.label}
                  </span>
                  {isSelected && <i className="fa-solid fa-check" style={{ fontSize: "11px", color: "var(--accent)" }}></i>}
                </div>
              );
            })
          )}
        </div>
      )}
    </div>
  );
}
