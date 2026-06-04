export default function ScheduleLoading() {
  return (
    <div className="narrow-panel" style={{ padding: "24px 16px" }}>
      <div style={{ height: "24px", width: "80px", borderRadius: "8px", background: "var(--border)", marginBottom: "24px" }} />
      {[1, 2, 3].map((i) => (
        <div key={i} style={{ marginBottom: "16px" }}>
          <div style={{ height: "14px", width: "60px", borderRadius: "6px", background: "var(--border)", marginBottom: "8px" }} />
          {[1, 2].map((j) => (
            <div key={j} style={{ marginBottom: "8px", padding: "14px 16px", borderRadius: "14px", background: "var(--surface)", border: "1px solid var(--border)" }}>
              <div style={{ height: "14px", width: "55%", borderRadius: "6px", background: "var(--border)", marginBottom: "6px" }} />
              <div style={{ height: "12px", width: "35%", borderRadius: "6px", background: "var(--border)" }} />
            </div>
          ))}
        </div>
      ))}
    </div>
  );
}
