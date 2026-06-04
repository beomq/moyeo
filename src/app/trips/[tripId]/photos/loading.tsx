export default function PhotosLoading() {
  return (
    <div className="narrow-panel" style={{ padding: "24px 16px" }}>
      <div style={{ height: "24px", width: "80px", borderRadius: "8px", background: "var(--border)", marginBottom: "24px" }} />
      <div style={{ display: "grid", gridTemplateColumns: "repeat(3, 1fr)", gap: "4px" }}>
        {Array.from({ length: 9 }).map((_, i) => (
          <div key={i} style={{ aspectRatio: "1", borderRadius: "8px", background: "var(--border)" }} />
        ))}
      </div>
    </div>
  );
}
