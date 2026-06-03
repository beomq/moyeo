import type { Photo } from "./types";

const originalRetentionDays = 3;
const oneDayMs = 24 * 60 * 60 * 1000;

export function originalExpiresAt(uploadedAt: Date): Date {
  return new Date(uploadedAt.getTime() + originalRetentionDays * oneDayMs);
}

export function canDownloadOriginal(photo: Photo, now: Date): boolean {
  if (photo.originalUrl === undefined || photo.originalExpiresAt === undefined) {
    return false;
  }
  return new Date(photo.originalExpiresAt).getTime() > now.getTime();
}

export function groupPhotosByDate(photos: readonly Photo[]): ReadonlyMap<string, readonly Photo[]> {
  const groups = new Map<string, Photo[]>();
  for (const photo of photos) {
    const date = photo.takenAt.slice(0, 10);
    const existing = groups.get(date) ?? [];
    groups.set(date, [...existing, photo]);
  }
  return groups;
}
