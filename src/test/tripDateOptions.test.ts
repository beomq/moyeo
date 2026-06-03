import { describe, expect, it } from "bun:test";
import { buildTripExpenseDateOptions, getTripExpenseDateOptionIdForDate, resolveTripExpenseDateOptionDate } from "@/lib/tripDateOptions";

describe("buildTripExpenseDateOptions", () => {
  it("lists before-trip, each trip date, and after-trip choices", () => {
    // Given: a three-day trip date range.
    const startDate = "2026-04-10";
    const endDate = "2026-04-12";

    // When: expense date choices are built for the range.
    const options = buildTripExpenseDateOptions(startDate, endDate);

    // Then: exact pre/post buckets and each travel day are available.
    expect(options).toEqual([
      { id: "before-trip", expenseDate: "2026-04-10", label: "여행 전" },
      { id: "date:2026-04-10", expenseDate: "2026-04-10", label: "4/10 (금)" },
      { id: "date:2026-04-11", expenseDate: "2026-04-11", label: "4/11 (토)" },
      { id: "date:2026-04-12", expenseDate: "2026-04-12", label: "4/12 (일)" },
      { id: "after-trip", expenseDate: "2026-04-12", label: "여행 후" }
    ]);
  });

  it("caps very long trip ranges to keep the dropdown bounded", () => {
    // Given: an accidentally huge trip range.
    const startDate = "2026-01-01";
    const endDate = "2028-01-31";

    // When: expense date choices are built.
    const options = buildTripExpenseDateOptions(startDate, endDate);

    // Then: one pre-trip bucket, at most one year of daily choices, and one post-trip bucket are rendered.
    expect(options).toHaveLength(368);
    expect(options[0]).toEqual({ id: "before-trip", expenseDate: "2026-01-01", label: "여행 전" });
    expect(options.at(-1)).toEqual({ id: "after-trip", expenseDate: "2028-01-31", label: "여행 후" });
  });
});

describe("getTripExpenseDateOptionIdForDate", () => {
  it("uses a travel bucket when a payment date is outside the trip range", () => {
    // Given: a trip window and dates before, during, and after it.
    const startDate = "2026-04-10";
    const endDate = "2026-04-12";

    // When / Then: outside dates collapse into coarse travel timing buckets.
    expect(getTripExpenseDateOptionIdForDate("2026-04-01", startDate, endDate)).toBe("before-trip");
    expect(getTripExpenseDateOptionIdForDate("2026-04-11", startDate, endDate)).toBe("date:2026-04-11");
    expect(getTripExpenseDateOptionIdForDate("2026-04-30", startDate, endDate)).toBe("after-trip");
  });
});

describe("resolveTripExpenseDateOptionDate", () => {
  it("keeps an in-range linked schedule date even when the dropdown range is capped", () => {
    // Given: a long trip whose rendered daily options are capped.
    const startDate = "2026-01-01";
    const endDate = "2028-01-31";
    const options = buildTripExpenseDateOptions(startDate, endDate);
    const selectedId = getTripExpenseDateOptionIdForDate("2027-06-01", startDate, endDate);

    // When: the hidden form date is resolved from a linked schedule id beyond rendered options.
    const expenseDate = resolveTripExpenseDateOptionDate(options, selectedId, startDate);

    // Then: the schedule date is preserved instead of silently falling back to the trip start.
    expect(expenseDate).toBe("2027-06-01");
  });
});
