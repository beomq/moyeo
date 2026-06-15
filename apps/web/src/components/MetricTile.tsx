type MetricTileProps = {
  readonly label: string;
  readonly value: string;
  readonly detail: string;
};

export function MetricTile({ label, value, detail }: MetricTileProps) {
  return (
    <article className="metric-tile">
      <span>{label}</span>
      <strong>{value}</strong>
      <p>{detail}</p>
    </article>
  );
}
