const DAY_LABELS = ["일", "월", "화", "수", "목", "금", "토"] as const;
const MAX_TRIP_DATE_OPTION_DAYS = 366;

export type TripExpenseDateOption = {
  readonly id: string;
  readonly expenseDate: string;
  readonly label: string;
};

export function getTripExpenseDateOptionId(date: string): string {
  return `date:${date}`;
}

export function getTripExpenseDateOptionIdForDate(date: string, startDate: string, endDate: string): string {
  if (date < startDate) return "before-trip";
  if (date > endDate) return "after-trip";
  return getTripExpenseDateOptionId(date);
}

export function resolveTripExpenseDateOptionDate(options: readonly TripExpenseDateOption[], selectedId: string, fallbackDate: string): string {
  const option = options.find((candidate) => candidate.id === selectedId);
  if (option !== undefined) return option.expenseDate;

  if (selectedId.startsWith("date:")) {
    const date = selectedId.slice("date:".length);
    return date === "" ? fallbackDate : date;
  }

  return fallbackDate;
}

export function buildTripExpenseDateOptions(startDate: string, endDate: string): readonly TripExpenseDateOption[] {
  const options: TripExpenseDateOption[] = [
    { id: "before-trip", expenseDate: startDate, label: "여행 전" }
  ];

  for (const date of getDatesInRange(startDate, endDate)) {
    options.push({
      id: getTripExpenseDateOptionId(date),
      expenseDate: date,
      label: formatTripDateLabel(date)
    });
  }

  options.push({ id: "after-trip", expenseDate: endDate, label: "여행 후" });
  return options;
}

function getDatesInRange(startDate: string, endDate: string): readonly string[] {
  const start = parseIsoDate(startDate);
  const end = parseIsoDate(endDate);
  if (start === null || end === null || start.getTime() > end.getTime()) return [startDate];

  const dates: string[] = [];
  const cursor = new Date(start);
  while (cursor.getTime() <= end.getTime() && dates.length < MAX_TRIP_DATE_OPTION_DAYS) {
    dates.push(formatIsoDate(cursor));
    cursor.setUTCDate(cursor.getUTCDate() + 1);
  }
  return dates;
}

function formatTripDateLabel(date: string): string {
  const parsed = parseIsoDate(date);
  if (parsed === null) return date;

  const month = parsed.getUTCMonth() + 1;
  const day = parsed.getUTCDate();
  const dayLabel = DAY_LABELS[parsed.getUTCDay()];
  return `${month}/${day} (${dayLabel})`;
}

function parseIsoDate(date: string): Date | null {
  const [yearText, monthText, dayText] = date.split("-");
  if (yearText === undefined || monthText === undefined || dayText === undefined) return null;

  const year = Number(yearText);
  const month = Number(monthText);
  const day = Number(dayText);
  if (!Number.isInteger(year) || !Number.isInteger(month) || !Number.isInteger(day)) return null;

  const parsed = new Date(Date.UTC(year, month - 1, day));
  if (parsed.getUTCFullYear() !== year || parsed.getUTCMonth() !== month - 1 || parsed.getUTCDate() !== day) {
    return null;
  }
  return parsed;
}

function formatIsoDate(date: Date): string {
  const year = date.getUTCFullYear();
  const month = String(date.getUTCMonth() + 1).padStart(2, "0");
  const day = String(date.getUTCDate()).padStart(2, "0");
  return `${year}-${month}-${day}`;
}
