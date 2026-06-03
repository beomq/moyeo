import type { Expense, Photo, Place, ScheduleItem, Trip, TripMember } from "@/lib/types";

export const trips: readonly Trip[] = [
  {
    id: "tokyo-2026",
    title: "Tokyo Spring Reset",
    startDate: "2026-04-10",
    endDate: "2026-04-15",
    description: JSON.stringify({ country: "일본", city: "도쿄", budgetLimit: 3000000 }),
    baseCurrency: "KRW",
    gphotosAlbumUrl: "https://photos.google.com/share/demo"
  },
  {
    id: "jeju-2026",
    title: "Jeju Workation Loop",
    startDate: "2026-08-22",
    endDate: "2026-08-25",
    description: JSON.stringify({ country: "대한민국", city: "제주", budgetLimit: 1500000 }),
    baseCurrency: "KRW"
  }
];

export const members: readonly TripMember[] = [
  { id: "u-owner", name: "Beom", role: "owner", status: "accepted", uploadCount: 128 },
  { id: "u-editor", name: "Mina", role: "editor", status: "accepted", uploadCount: 76 },
  { id: "u-viewer", name: "Joon", role: "viewer", status: "accepted", uploadCount: 12 }
];

export const places: readonly Place[] = [
  {
    id: "haneda",
    tripId: "tokyo-2026",
    name: "Haneda Airport",
    address: "3-3-2 Hanedakuko, Ota City, Tokyo",
    lat: 35.5494,
    lng: 139.7798,
    category: "airport",
    memo: "도착 후 Suica 충전, 공항버스 대신 전철 이동.",
    review: "제3터미널 동선이 짧아 밤 도착에 적합."
  },
  {
    id: "asakusa-hotel",
    tripId: "tokyo-2026",
    name: "Asakusa Riverside Stay",
    address: "2 Chome Asakusa, Taito City, Tokyo",
    lat: 35.7148,
    lng: 139.7967,
    category: "accommodation",
    memo: "여러 날 사진이 섞이므로 사진 태그에 일정도 함께 지정.",
    review: "긴자선 접근성이 좋아 아침 이동이 편함."
  },
  {
    id: "tsuta",
    tripId: "tokyo-2026",
    name: "Japanese Soba Noodles Tsuta",
    address: "1 Chome-14-1 Sugamo, Toshima City, Tokyo",
    lat: 35.7336,
    lng: 139.7393,
    category: "restaurant",
    memo: "라멘 4,800엔, 항목별 분할 테스트에 적합.",
    review: "대기 시간은 길지만 여행 첫날 하이라이트."
  },
  {
    id: "sensoji",
    tripId: "tokyo-2026",
    name: "Senso-ji",
    address: "2 Chome-3-1 Asakusa, Taito City, Tokyo",
    lat: 35.7148,
    lng: 139.7967,
    category: "landmark",
    memo: "아침 산책과 사진 그룹 보기 기준 장소.",
    review: "혼잡 전 8시 방문 추천."
  }
];
