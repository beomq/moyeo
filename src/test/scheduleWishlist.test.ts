import { describe, expect, it } from "bun:test";
import {
  coverImageFromPlaceMemo,
  createWishlistScheduleDescription,
  memoTextFromPlaceMemo,
  nextConfirmedSortOrderForDate,
  normalizeScheduleStatus,
  parseScheduleMeta,
  summarizeScheduleVotes,
  timelineSchedulesForDate
} from "@/lib/scheduleWishlist";
import type { ScheduleItem, ScheduleVote } from "@/lib/types";

function scheduleFixture(
  id: string,
  status: ScheduleItem["status"],
  startAt: string,
  sortOrder: number
): ScheduleItem {
  return {
    id,
    tripId: "trip-id",
    title: id,
    description: "",
    startAt,
    endAt: startAt,
    sortOrder,
    createdBy: "creator-id",
    status
  };
}

function voteFixture(id: string, scheduleId: string, userId: string, vote: boolean): ScheduleVote {
  return {
    id,
    tripId: "trip-id",
    scheduleId,
    userId,
    vote,
    createdAt: "2026-06-05T00:00:00.000Z"
  };
}

describe("schedule wishlist helpers", () => {
  it("normalizes unknown schedule statuses to confirmed", () => {
    expect(normalizeScheduleStatus("wishlist")).toBe("wishlist");
    expect(normalizeScheduleStatus("confirmed")).toBe("confirmed");
    expect(normalizeScheduleStatus("draft")).toBe("confirmed");
    expect(normalizeScheduleStatus(null)).toBe("confirmed");
  });

  it("turns place memo into schedule metadata without keeping cover image markup", () => {
    const description = createWishlistScheduleDescription(
      "[coverImage: /api/places/photo?name=abc]\n예약 필수\nhttps://youtu.be/example"
    );

    const meta = parseScheduleMeta(description);

    expect(meta.memo).toBe("예약 필수");
    expect(meta.links).toEqual([
      {
        type: "youtube",
        url: "https://youtu.be/example"
      }
    ]);
  });

  it("extracts candidate cover image and visible memo from place memo", () => {
    const memo = "[coverImage: /api/places/photo?name=abc]\n창가 자리 확인";

    expect(coverImageFromPlaceMemo(memo)).toBe("/api/places/photo?name=abc");
    expect(memoTextFromPlaceMemo(memo)).toBe("창가 자리 확인");
  });

  it("parses legacy string links and typed links from schedule descriptions", () => {
    const meta = parseScheduleMeta(JSON.stringify({
      memo: "후보 장소",
      links: [
        "https://blog.example/review",
        { type: "youtube", url: "https://youtube.com/watch?v=abc", comment: "브이로그" }
      ]
    }));

    expect(meta).toEqual({
      memo: "후보 장소",
      links: [
        { type: "blog", url: "https://blog.example/review" },
        { type: "youtube", url: "https://youtube.com/watch?v=abc", comment: "브이로그" }
      ]
    });
  });

  it("summarizes votes for one wishlist schedule and resolves the current user's vote", () => {
    const summary = summarizeScheduleVotes([
      voteFixture("v1", "wishlist-a", "user-a", true),
      voteFixture("v2", "wishlist-a", "user-b", false),
      voteFixture("v3", "wishlist-a", "user-c", true),
      voteFixture("v4", "wishlist-b", "user-a", false)
    ], "wishlist-a", "user-b");

    expect(summary.up).toBe(2);
    expect(summary.down).toBe(1);
    expect(summary.myVote).toBe(false);
    expect(summary.votes.map((vote) => vote.id)).toEqual(["v1", "v2", "v3"]);
  });

  it("keeps wishlist schedules out of confirmed schedule timelines", () => {
    const schedules = [
      scheduleFixture("later-confirmed", "confirmed", "2026-07-10T14:00:00+09:00", 2),
      scheduleFixture("wishlist", "wishlist", "2026-07-10T10:00:00+09:00", 9999),
      scheduleFixture("earlier-confirmed", "confirmed", "2026-07-10T09:00:00+09:00", 1),
      scheduleFixture("other-day", "confirmed", "2026-07-11T09:00:00+09:00", 1)
    ];

    const result = timelineSchedulesForDate(schedules, "2026-07-10");

    expect(result.map((item) => item.id)).toEqual(["earlier-confirmed", "later-confirmed"]);
  });

  it("computes the next confirmed sort order for a date while ignoring wishlist placeholders", () => {
    const schedules = [
      scheduleFixture("confirmed-a", "confirmed", "2026-07-10T09:00:00+09:00", 1),
      scheduleFixture("wishlist", "wishlist", "2026-07-10T10:00:00+09:00", 9999),
      scheduleFixture("confirmed-b", "confirmed", "2026-07-10T12:00:00+09:00", 4)
    ];

    expect(nextConfirmedSortOrderForDate(schedules, "2026-07-10")).toBe(5);
    expect(nextConfirmedSortOrderForDate(schedules, "2026-07-11")).toBe(1);
  });
});
