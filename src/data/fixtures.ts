import { trips, members, places } from "./mock";
import type { Expense, Photo, ScheduleItem } from "@/lib/types";

export const schedules: readonly ScheduleItem[] = [
  {
    id: "arrival",
    tripId: "tokyo-2026",
    placeId: "haneda",
    title: "도착과 숙소 이동",
    description: "공항에서 전철로 아사쿠사 숙소 이동",
    startAt: "2026-04-10T18:30:00+09:00",
    endAt: "2026-04-10T21:00:00+09:00",
    sortOrder: 1,
    createdBy: "u-owner"
  },
  {
    id: "ramen-walk",
    tripId: "tokyo-2026",
    placeId: "tsuta",
    title: "스가모 라멘과 아사쿠사 산책",
    description: "식비 기록 후 센소지 야간 산책",
    startAt: "2026-04-11T11:00:00+09:00",
    endAt: "2026-04-11T19:00:00+09:00",
    sortOrder: 2,
    createdBy: "u-owner"
  }
];

export const expenses: readonly Expense[] = [
  {
    id: "ramen",
    tripId: "tokyo-2026",
    title: "츠타 라멘",
    totalAmount: 9600,
    currency: "JPY",
    fxRate: 9.1,
    amountBase: 87360,
    paidBy: "u-owner",
    splitType: "equal",
    expenseDate: "2026-04-11",
    participants: [
      { userId: "u-owner", amount: 29120, isSettled: false },
      { userId: "u-editor", amount: 29120, isSettled: false },
      { userId: "u-viewer", amount: 29120, isSettled: true }
    ]
  },
  {
    id: "airport-train",
    tripId: "tokyo-2026",
    title: "공항 전철",
    totalAmount: 3600,
    currency: "JPY",
    fxRate: 9.1,
    amountBase: 32760,
    paidBy: "u-editor",
    splitType: "equal",
    expenseDate: "2026-04-10",
    participants: [
      { userId: "u-owner", amount: 10920, isSettled: false },
      { userId: "u-editor", amount: 10920, isSettled: false },
      { userId: "u-viewer", amount: 10920, isSettled: false }
    ]
  }
];

export const photos: readonly Photo[] = [
  {
    id: "p-arrival",
    tripId: "tokyo-2026",
    placeId: "haneda",
    scheduleId: "arrival",
    uploadedBy: "u-owner",
    thumbnailUrl: "/photo-thumb-arrival.svg",
    compressedUrl: "/photo-compressed-arrival.svg",
    originalUrl: "/photo-original-arrival.svg",
    originalExpiresAt: "2026-04-13T18:30:00+09:00",
    takenAt: "2026-04-10T18:42:00+09:00",
    fileSize: 820000
  },
  {
    id: "p-sensoji",
    tripId: "tokyo-2026",
    placeId: "sensoji",
    scheduleId: "ramen-walk",
    uploadedBy: "u-editor",
    thumbnailUrl: "/photo-thumb-sensoji.svg",
    compressedUrl: "/photo-compressed-sensoji.svg",
    takenAt: "2026-04-11T08:15:00+09:00",
    fileSize: 540000
  }
];

export function getTrip(tripId: string) {
  return trips.find((trip) => trip.id === tripId);
}

export function getTripMembers() {
  return members;
}

export function getTripPlaces(tripId: string) {
  return places.filter((place) => place.tripId === tripId);
}

export function getTripSchedules(tripId: string) {
  return schedules.filter((item) => item.tripId === tripId).sort((left, right) => left.sortOrder - right.sortOrder);
}

export function getTripExpenses(tripId: string) {
  return expenses.filter((expense) => expense.tripId === tripId);
}

export function getTripPhotos(tripId: string) {
  return photos.filter((photo) => photo.tripId === tripId);
}
