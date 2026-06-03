import { listTrips, getTripWorkspace } from "@/data/tripRepository";
import { MyPageClient } from "./MyPageClient";

export default async function MyPage() {
  const trips = await listTrips();
  
  // Consolidate data across all trips
  const allWorkspacePromises = trips.map((t) => getTripWorkspace(t.id));
  const workspaces = await Promise.all(allWorkspacePromises);

  // Statistics calculation
  let totalSpending = 0;
  const companionCounts: Record<string, { count: number; trips: string[] }> = {};
  const categorySpending = {
    식비: 0,
    쇼핑: 0,
    교통: 0,
    숙박: 0,
    기타: 0
  };

  workspaces.forEach((ws) => {
    if (ws === null) return;
    
    // 1. Total Spending (Summing base amount KRW of all expenses)
    ws.expenses.forEach((exp) => {
      totalSpending += exp.amountBase;

      // Categorize spending based on title keywords
      const title = exp.title.toLowerCase();
      if (title.includes("먹") || title.includes("식") || title.includes("야끼니꾸") || title.includes("라멘") || title.includes("카페") || title.includes("밥") || title.includes("디저트")) {
        categorySpending["식비"] += exp.amountBase;
      } else if (title.includes("쇼핑") || title.includes("돈키호테") || title.includes("마트") || title.includes("선물") || title.includes("편의점")) {
        categorySpending["쇼핑"] += exp.amountBase;
      } else if (title.includes("주유") || title.includes("차") || title.includes("렌트") || title.includes("택시") || title.includes("기차") || title.includes("항공") || title.includes("비행기") || title.includes("버스")) {
        categorySpending["교통"] += exp.amountBase;
      } else if (title.includes("호텔") || title.includes("에어비앤비") || title.includes("숙소") || title.includes("민박")) {
        categorySpending["숙박"] += exp.amountBase;
      } else {
        categorySpending["기타"] += exp.amountBase;
      }
    });

    // 2. Companions count (excluding default self-identities for demo if possible)
    ws.members.forEach((member) => {
      // In demo or supabase, let's group by member names
      const name = member.name;
      if (!companionCounts[name]) {
        companionCounts[name] = { count: 0, trips: [] };
      }
      companionCounts[name].count += 1;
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
    />
  );
}
