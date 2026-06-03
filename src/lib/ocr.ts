export type ReceiptOcrCandidates = {
  readonly storeName: string | null;
  readonly date: string | null;
  readonly totalAmount: number | null;
  readonly text: string;
};

const totalKeywords = ["합계", "총액", "결제금액", "total", "amount", "合計", "税込", "お会計"] as const;

function normalizedLines(text: string): readonly string[] {
  return text
    .split(/\r?\n/u)
    .map((line) => line.trim())
    .filter((line) => line.length > 0);
}

function parseDateCandidate(text: string): string | null {
  const isoLike = text.match(/(20\d{2})[-/.년年\s]*(\d{1,2})[-/.월月\s]*(\d{1,2})/u);
  if (isoLike === null) {
    return null;
  }
  const year = isoLike[1];
  const month = isoLike[2]?.padStart(2, "0");
  const day = isoLike[3]?.padStart(2, "0");
  if (year === undefined || month === undefined || day === undefined) {
    return null;
  }
  return `${year}-${month}-${day}`;
}

function parseMoneyValue(text: string): number | null {
  const matches = [...text.matchAll(/(?:₩|¥|円|KRW|JPY)?\s*([0-9]{1,3}(?:[,，][0-9]{3})+|[0-9]+)(?:\.\d{1,2})?/giu)];
  const values = matches
    .map((match) => match[1])
    .filter((value): value is string => value !== undefined)
    .map((value) => Number(value.replaceAll(/[，,]/gu, "")))
    .filter((value) => Number.isFinite(value) && value > 0);
  return values.length === 0 ? null : Math.max(...values);
}

function parseTotalAmount(lines: readonly string[]): number | null {
  for (const line of lines) {
    const lower = line.toLowerCase();
    if (totalKeywords.some((keyword) => lower.includes(keyword.toLowerCase()))) {
      const value = parseMoneyValue(line);
      if (value !== null) {
        return value;
      }
    }
  }
  return parseMoneyValue(lines.filter((line) => parseDateCandidate(line) === null).join("\n"));
}

function parseStoreName(lines: readonly string[]): string | null {
  const candidate = lines.find((line) => parseDateCandidate(line) === null && parseMoneyValue(line) === null);
  return candidate ?? null;
}

export function parseReceiptOcrText(text: string): ReceiptOcrCandidates {
  const lines = normalizedLines(text);
  return {
    storeName: parseStoreName(lines),
    date: parseDateCandidate(text),
    totalAmount: parseTotalAmount(lines),
    text
  };
}
