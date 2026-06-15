import { describe, expect, it } from "bun:test";
import { buildLocalDateTimeWithOffset, isTimeUnspecifiedDateTime } from "@/lib/scheduleDateTime";

describe("schedule date-time helpers", () => {
  it("stores an unspecified time as local midnight with an explicit offset", () => {
    const result = buildLocalDateTimeWithOffset({
      date: "2026-04-11",
      time: "",
      offsetMinutes: 540
    });

    expect(result).toBe("2026-04-11T00:00:00+09:00");
  });

  it("stores a selected time with the same explicit local offset", () => {
    const result = buildLocalDateTimeWithOffset({
      date: "2026-04-11",
      time: "13:45",
      offsetMinutes: 540
    });

    expect(result).toBe("2026-04-11T13:45:00+09:00");
  });

  it("treats legacy UTC midnight schedules as unspecified time", () => {
    expect(isTimeUnspecifiedDateTime("2026-04-11T00:00:00+00:00")).toBe(true);
  });
});
