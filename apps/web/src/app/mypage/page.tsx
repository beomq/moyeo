import { getAuthenticatedViewerId, getTripWorkspace } from "@/data/tripRepository";
import { listTrips } from "@/data/tripListRepository";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { signAvatarUrl } from "@/lib/supabase/avatar";
import { parseTripId } from "@/lib/workspaceIdentity";
import { MyPageClient } from "./MyPageClient";

export const dynamic = "force-dynamic";

type CurrentProfile = {
  readonly id: string;
  readonly email: string;
  readonly name: string | null;
  readonly avatarUrl: string | null;
};

async function getCurrentProfile(): Promise<CurrentProfile | null> {
  const supabase = await createSupabaseServerClient();
  if (supabase === null) {
    return null;
  }
  const { data: authData, error: authError } = await supabase.auth.getUser();
  if (authError !== null || authData.user === null) {
    return null;
  }
  const fallbackEmail = authData.user.email ?? "여행자";
  const { data: profile } = await supabase
    .from("profiles")
    .select("id, email, name, avatar_url")
    .eq("id", authData.user.id)
    .maybeSingle();

  const avatarUrl = await signAvatarUrl(supabase, profile?.avatar_url ?? null);

  return {
    id: authData.user.id,
    email: profile?.email ?? fallbackEmail,
    name: profile?.name ?? null,
    avatarUrl
  };
}

// 여행 기준통화(예: JPY)로 기록된 amount_base를 마이페이지 표시용 원화(KRW)로 환산한다.
// open.er-api 1 KRW당 외화 환율을 받아 KRW = amountBase / rate 로 역산하고, 실패 시 고정 환율로 폴백한다.
const FALLBACK_FX_TO_KRW: Record<string, number> = { JPY: 9.1, USD: 1350, EUR: 1450 };

async function fetchKrwRates(): Promise<Record<string, number> | null> {
  try {
    const res = await fetch("https://open.er-api.com/v6/latest/KRW", { next: { revalidate: 3600 } });
    if (!res.ok) {
      return null;
    }
    const data = await res.json();
    return (data?.rates as Record<string, number> | undefined) ?? null;
  } catch {
    return null;
  }
}

function convertBaseToKrw(amountBase: number, baseCurrency: string, rates: Record<string, number> | null): number {
  if (baseCurrency === "KRW") {
    return amountBase;
  }
  const liveRate = rates?.[baseCurrency];
  if (typeof liveRate === "number" && liveRate > 0) {
    return Math.round(amountBase / liveRate);
  }
  const fallback = FALLBACK_FX_TO_KRW[baseCurrency];
  return typeof fallback === "number" ? Math.round(amountBase * fallback) : amountBase;
}

export default async function MyPage() {
  const currentProfile = await getCurrentProfile();
  const viewerId = await getAuthenticatedViewerId();
  const trips = viewerId === null ? [] : await listTrips(viewerId);

  const allWorkspacePromises =
    viewerId === null
      ? []
      : trips.flatMap((trip) => {
          const tripId = parseTripId(trip.id);
          return tripId === null ? [] : [getTripWorkspace(viewerId, tripId)];
        });
  const [workspaces, krwRates] = await Promise.all([Promise.all(allWorkspacePromises), fetchKrwRates()]);

  // Statistics calculation
  let totalSpending = 0;
  const companionCounts: Record<string, { count: number; trips: string[]; avatarUrl?: string }> = {};
  const categorySpending = {
    식비: 0,
    쇼핑: 0,
    교통: 0,
    숙박: 0,
    기타: 0
  };

  workspaces.forEach((ws) => {
    if (ws === null) return;
    
    // 1. Total Spending (각 여행 기준통화 amount_base를 원화로 환산해 합산)
    ws.expenses.forEach((exp) => {
      const amountKrw = convertBaseToKrw(exp.amountBase, ws.trip.baseCurrency, krwRates);
      totalSpending += amountKrw;

      // Categorize spending based on title keywords
      const title = exp.title.toLowerCase();
      if (title.includes("먹") || title.includes("식") || title.includes("야끼니꾸") || title.includes("라멘") || title.includes("카페") || title.includes("밥") || title.includes("디저트")) {
        categorySpending["식비"] += amountKrw;
      } else if (title.includes("쇼핑") || title.includes("돈키호테") || title.includes("마트") || title.includes("선물") || title.includes("편의점")) {
        categorySpending["쇼핑"] += amountKrw;
      } else if (title.includes("주유") || title.includes("차") || title.includes("렌트") || title.includes("택시") || title.includes("기차") || title.includes("항공") || title.includes("비행기") || title.includes("버스")) {
        categorySpending["교통"] += amountKrw;
      } else if (title.includes("호텔") || title.includes("에어비앤비") || title.includes("숙소") || title.includes("민박")) {
        categorySpending["숙박"] += amountKrw;
      } else {
        categorySpending["기타"] += amountKrw;
      }
    });

    // 2. Companions count (excluding the current profile when available)
    ws.members.forEach((member) => {
      if (currentProfile !== null && member.id === currentProfile.id) {
        return;
      }
      // Group by member names across trips.
      const name = member.name;
      if (!companionCounts[name]) {
        companionCounts[name] = { count: 0, trips: [] };
      }
      companionCounts[name].count += 1;
      if (member.avatarUrl && !companionCounts[name].avatarUrl) {
        companionCounts[name].avatarUrl = member.avatarUrl;
      }
      if (!companionCounts[name].trips.includes(ws.trip.title)) {
        companionCounts[name].trips.push(ws.trip.title);
      }
    });
  });

  const companionsList = Object.entries(companionCounts)
    .map(([name, data]) => ({ name, ...data }))
    .sort((a, b) => b.count - a.count);

  return (
    <MyPageClient
      totalTrips={trips.length}
      totalSpending={totalSpending}
      categorySpending={categorySpending}
      companions={companionsList}
      currentProfile={currentProfile}
    />
  );
}
