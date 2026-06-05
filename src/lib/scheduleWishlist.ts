import { localDateStringFromDateTime } from "@/lib/scheduleDateTime";
import type { ScheduleItem, ScheduleStatus, ScheduleVote } from "@/lib/types";

export type ScheduleLink = {
  readonly type: "youtube" | "blog";
  readonly url: string;
  readonly comment?: string;
};

export type ScheduleMeta = {
  readonly memo: string;
  readonly links: readonly ScheduleLink[];
};

export type ScheduleVoteSummary = {
  readonly up: number;
  readonly down: number;
  readonly votes: readonly ScheduleVote[];
  readonly myVote?: boolean;
};

const urlPattern = /https?:\/\/[^\s]+/g;

export function normalizeScheduleStatus(value: unknown): ScheduleStatus {
  return value === "wishlist" ? "wishlist" : "confirmed";
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

export function memoTextFromPlaceMemo(memo: string | null | undefined): string {
  return (memo ?? "").replace(/^\[coverImage:\s*[^\]]+\]\n?/u, "").trim();
}

export function coverImageFromPlaceMemo(memo: string | null | undefined): string | null {
  const match = (memo ?? "").match(/^\[coverImage:\s*([^\]]+)\]/u);
  return match?.[1] ?? null;
}

function stripCoverImageMarkup(memo: string): string {
  return memo.replace(/^\[coverImage:\s*[^\]]+\]\n?/, "").trim();
}

function cleanUrl(value: string): string {
  return value.replace(/[),.。]+$/u, "");
}

function uniqueValues(values: readonly string[]): readonly string[] {
  return Array.from(new Set(values));
}

function extractUrls(text: string): readonly string[] {
  return uniqueValues(Array.from(text.matchAll(urlPattern), (match) => cleanUrl(match[0])));
}

function linkTypeForUrl(url: string): ScheduleLink["type"] {
  return url.includes("youtube.com") || url.includes("youtu.be") ? "youtube" : "blog";
}

function normalizeScheduleLink(value: unknown): ScheduleLink | null {
  if (typeof value === "string") {
    const url = cleanUrl(value.trim());
    return url.length === 0 ? null : { type: linkTypeForUrl(url), url };
  }

  if (!isRecord(value)) {
    return null;
  }
  const rawUrl = value["url"];
  if (typeof rawUrl !== "string") {
    return null;
  }

  const url = cleanUrl(rawUrl.trim());
  if (url.length === 0) {
    return null;
  }

  const rawType = value["type"];
  const rawComment = value["comment"];
  const explicitType = rawType === "youtube" || rawType === "blog" ? rawType : linkTypeForUrl(url);
  const comment = typeof rawComment === "string" && rawComment.trim().length > 0
    ? rawComment.trim()
    : undefined;

  return {
    type: explicitType,
    url,
    ...(comment === undefined ? {} : { comment })
  };
}

export function parseScheduleMeta(description: string | null | undefined): ScheduleMeta {
  const rawDescription = (description ?? "").trim();
  if (rawDescription.length === 0) {
    return { memo: "", links: [] };
  }

  if (rawDescription.startsWith("{") && rawDescription.endsWith("}")) {
    try {
      const parsed: unknown = JSON.parse(rawDescription);
      if (isRecord(parsed)) {
        const rawMemo = parsed["memo"];
        const rawLinks = parsed["links"];
        const memo = typeof rawMemo === "string" ? stripCoverImageMarkup(rawMemo) : "";
        const links = Array.isArray(rawLinks)
          ? rawLinks.flatMap((link) => {
              const normalized = normalizeScheduleLink(link);
              return normalized === null ? [] : [normalized];
            })
          : [];
        return { memo, links };
      }
    } catch (error) {
      if (!(error instanceof SyntaxError)) {
        throw error;
      }
    }
  }

  const stripped = stripCoverImageMarkup(rawDescription);
  const links = extractUrls(stripped).map((url) => ({ type: linkTypeForUrl(url), url }));
  const memo = stripped.replace(urlPattern, "").trim();
  return { memo, links };
}

export function createWishlistScheduleDescription(placeMemo: string | null | undefined): string {
  const meta = parseScheduleMeta(placeMemo);
  return JSON.stringify(meta);
}

export function summarizeScheduleVotes(
  votes: readonly ScheduleVote[],
  scheduleId: string,
  currentUserId: string | null | undefined
): ScheduleVoteSummary {
  const scheduleVotes = votes.filter((vote) => vote.scheduleId === scheduleId);
  const myVote = currentUserId === null || currentUserId === undefined
    ? undefined
    : scheduleVotes.find((vote) => vote.userId === currentUserId)?.vote;

  return {
    up: scheduleVotes.filter((vote) => vote.vote).length,
    down: scheduleVotes.filter((vote) => !vote.vote).length,
    votes: scheduleVotes,
    ...(myVote === undefined ? {} : { myVote })
  };
}

export function timelineSchedulesForDate(
  schedules: readonly ScheduleItem[],
  selectedDate: string
): readonly ScheduleItem[] {
  return schedules
    .filter((schedule) => schedule.status === "confirmed")
    .filter((schedule) => localDateStringFromDateTime(schedule.startAt ?? "", selectedDate) === selectedDate)
    .sort((left, right) => left.sortOrder - right.sortOrder);
}

export function nextConfirmedSortOrderForDate(
  schedules: readonly ScheduleItem[],
  selectedDate: string
): number {
  const confirmedSchedules = timelineSchedulesForDate(schedules, selectedDate);
  if (confirmedSchedules.length === 0) {
    return 1;
  }
  return Math.max(...confirmedSchedules.map((schedule) => schedule.sortOrder)) + 1;
}
