export default function TripDashboardLoading() {
  return (
    <div className="narrow-panel" style={{ padding: "24px 16px" }}>
      {/* 헤더 */}
      <div style={{ height: "28px", width: "50%", borderRadius: "8px", background: "var(--border)", marginBottom: "8px" }} />
      <div style={{ height: "16px", width: "35%", borderRadius: "6px", background: "var(--border)", marginBottom: "28px" }} />
      {/* 카드들 */}
      {[1, 2, 3, 4].map((i) => (
        <div
          key={i}
          style={{
            marginBottom: "12px",
            padding: "20px",
            borderRadius: "20px",
            background: "var(--surface)",
            border: "1px solid var(--border)",
          }}
        >
          <div style={{ height: "16px", width: "40%", borderRadius: "6px", background: "var(--border)", marginBottom: "12px" }} />
          <div style={{ height: "14px", width: "70%", borderRadius: "6px", background: "var(--border)", marginBottom: "8px" }} />
          <div style={{ height: "14px", width: "55%", borderRadius: "6px", background: "var(--border)" }} />
        </div>
      ))}
    </div>
  );
}
