export default function ScheduleDetailLoading() {
  return (
    <div className="narrow-panel" style={{ padding: "24px 16px" }}>
      <div style={{ height: "24px", width: "48px", borderRadius: "8px", background: "var(--border)", marginBottom: "24px" }} />
      <div style={{ height: "22px", width: "65%", borderRadius: "8px", background: "var(--border)", marginBottom: "8px" }} />
      <div style={{ height: "16px", width: "45%", borderRadius: "6px", background: "var(--border)", marginBottom: "28px" }} />
      {[1, 2, 3].map((i) => (
        <div
          key={i}
          style={{
            marginBottom: "12px",
            padding: "18px",
            borderRadius: "16px",
            background: "var(--surface)",
            border: "1px solid var(--border)",
          }}
        >
          <div style={{ height: "14px", width: "30%", borderRadius: "6px", background: "var(--border)", marginBottom: "10px" }} />
          <div style={{ height: "14px", width: "80%", borderRadius: "6px", background: "var(--border)" }} />
        </div>
      ))}
    </div>
  );
}
