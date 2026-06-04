export default function TripsLoading() {
  return (
    <div className="narrow-panel" style={{ padding: "24px 16px" }}>
      <div style={{ height: "28px", width: "120px", borderRadius: "8px", background: "var(--border)", marginBottom: "24px" }} />
      {[1, 2, 3].map((i) => (
        <div
          key={i}
          className="card"
          style={{
            marginBottom: "12px",
            padding: "20px",
            borderRadius: "20px",
            background: "var(--surface)",
            border: "1px solid var(--border)",
          }}
        >
          <div style={{ height: "20px", width: "60%", borderRadius: "6px", background: "var(--border)", marginBottom: "10px" }} />
          <div style={{ height: "14px", width: "40%", borderRadius: "6px", background: "var(--border)", marginBottom: "8px" }} />
          <div style={{ height: "14px", width: "30%", borderRadius: "6px", background: "var(--border)" }} />
        </div>
      ))}
    </div>
  );
}
