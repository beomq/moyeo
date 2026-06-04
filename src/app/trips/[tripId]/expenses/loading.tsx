export default function ExpensesLoading() {
  return (
    <div className="narrow-panel" style={{ padding: "24px 16px" }}>
      <div style={{ height: "24px", width: "80px", borderRadius: "8px", background: "var(--border)", marginBottom: "24px" }} />
      {[1, 2, 3, 4].map((i) => (
        <div key={i} style={{ marginBottom: "10px", padding: "16px 20px", borderRadius: "16px", background: "var(--surface)", border: "1px solid var(--border)", display: "flex", justifyContent: "space-between", alignItems: "center" }}>
          <div>
            <div style={{ height: "15px", width: "120px", borderRadius: "6px", background: "var(--border)", marginBottom: "8px" }} />
            <div style={{ height: "13px", width: "80px", borderRadius: "6px", background: "var(--border)" }} />
          </div>
          <div style={{ height: "18px", width: "60px", borderRadius: "6px", background: "var(--border)" }} />
        </div>
      ))}
    </div>
  );
}
