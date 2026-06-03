const DATE_PATTERN = /^\d{4}-\d{2}-\d{2}$/u;
const TIME_PATTERN = /^\d{2}:\d{2}$/u;

function timezoneOffsetString(offsetMinutes: number): string {
  const sign = offsetMinutes >= 0 ? "+" : "-";
  const absolute = Math.abs(offsetMinutes);
  const hours = String(Math.floor(absolute / 60)).padStart(2, "0");
  const minutes = String(absolute % 60).padStart(2, "0");
  return `${sign}${hours}:${minutes}`;
}

export function currentTimezoneOffsetMinutes(date: string, time: string): number {
  const localDate = new Date(`${date}T${time}:00`);
  return -localDate.getTimezoneOffset();
}

export function buildLocalDateTimeWithOffset(input: {
  readonly date: string;
  readonly time?: string;
  readonly offsetMinutes?: number;
}): string {
  if (!DATE_PATTERN.test(input.date)) {
    throw new Error("invalid_schedule_date");
  }
  const normalizedTime = input.time && input.time.trim().length > 0 ? input.time.trim() : "00:00";
  if (!TIME_PATTERN.test(normalizedTime)) {
    throw new Error("invalid_schedule_time");
  }
  const offsetMinutes = input.offsetMinutes ?? currentTimezoneOffsetMinutes(input.date, normalizedTime);
  return `${input.date}T${normalizedTime}:00${timezoneOffsetString(offsetMinutes)}`;
}

export function localDateStringFromDateTime(value: string, fallbackDate: string): string {
  const parsed = new Date(value);
  if (!Number.isFinite(parsed.getTime())) {
    return value.split("T")[0] ?? fallbackDate;
  }
  const year = parsed.getFullYear();
  const month = String(parsed.getMonth() + 1).padStart(2, "0");
  const day = String(parsed.getDate()).padStart(2, "0");
  return `${year}-${month}-${day}`;
}

export function isTimeUnspecifiedDateTime(value: string): boolean {
  if (/T00:00(?::00(?:\.000)?)?(?:Z|\+00:00)?$/u.test(value)) {
    return true;
  }
  const parsed = new Date(value);
  return Number.isFinite(parsed.getTime()) && parsed.getHours() === 0 && parsed.getMinutes() === 0;
}
