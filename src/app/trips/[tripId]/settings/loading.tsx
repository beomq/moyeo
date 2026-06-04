export default function SettingsLoading() {
  return (
    <div className="narrow-panel" style={{ padding: "24px 16px" }}>
      <div style={{ height: "24px", width: "80px", borderRadius: "8px", background: "var(--border)", marginBottom: "24px" }} />
      {[1, 2].map((i) => (
        <div key={i} style={{ marginBottom: "12px", padding: "20px", borderRadius: "16px", background: "var(--surface)", border: "1px solid var(--border)" }}>
          <div style={{ height: "15px", width: "50%", borderRadius: "6px", background: "var(--border)", marginBottom: "10px" }} />
          <div style={{ height: "13px", width: "70%", borderRadius: "6px", background: "var(--border)" }} />
        </div>
      ))}
    </div>
  );
}
