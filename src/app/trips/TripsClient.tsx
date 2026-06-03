"use client";

import { useState, useEffect } from "react";
import Link from "next/link";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";
import type { Trip } from "@/lib/types";

type TripsClientProps = {
  readonly trips: readonly Trip[];
};

export function TripsClient({ trips }: TripsClientProps) {
  const [userEmail, setUserEmail] = useState<string | null>(null);

  useEffect(() => {
    async function fetchUser() {
      const supabase = createSupabaseBrowserClient();
      if (supabase !== null) {
        const { data: { user } } = await supabase.auth.getUser();
        if (user) {
          setUserEmail(user.email ?? "여행자");
        }
      }
    }
    fetchUser();
  }, []);

  // Determine background image based on metadata or title keywords
  function getTripImage(trip: Trip): string {
    try {
      if (trip.description && trip.description.startsWith("{")) {
        const parsed = JSON.parse(trip.description);
        if (parsed.coverImageUrl) return parsed.coverImageUrl;
      }
    } catch {
      // Fallback
    }

    const title = trip.title;
    const lower = title.toLowerCase();
    if (lower.includes("tokyo") || lower.includes("도쿄")) {
      return "https://images.unsplash.com/photo-1540959733332-eab4deabeeaf?q=80&w=800&auto=format&fit=crop";
    }
    if (lower.includes("jeju") || lower.includes("제주")) {
      return "https://images.unsplash.com/photo-1507525428034-b723cf961d3e?q=80&w=800&auto=format&fit=crop";
    }
    if (lower.includes("kagoshima") || lower.includes("가고시마")) {
      return "https://images.unsplash.com/photo-1570116641554-325272a2754d?q=80&w=800&auto=format&fit=crop";
    }
    return "https://images.unsplash.com/photo-1506012787146-f92b2d7d6d96?q=80&w=800&auto=format&fit=crop";
  }

  // Calculate dynamic status badge like "Active", "D-Days", or "Ended"
  function getTripStatus(startDate: string, endDate: string): { text: string; color?: string; style?: React.CSSProperties } {
    const today = new Date();
    const start = new Date(startDate);
    const end = new Date(endDate);
    
    // Normalize time to compare only dates
    today.setHours(0, 0, 0, 0);
    start.setHours(0, 0, 0, 0);
    end.setHours(0, 0, 0, 0);

    if (today >= start && today <= end) {
      return { text: "여행 중" };
    } else if (today < start) {
      const diffTime = Math.abs(start.getTime() - today.getTime());
      const diffDays = Math.ceil(diffTime / (1000 * 60 * 60 * 24));
      return { text: `D-${diffDays}`, style: { color: "var(--muted)" } };
    } else {
      return { text: "종료", style: { color: "var(--muted)", background: "var(--bg)" } };
    }
  }

  const userInitials = userEmail ? userEmail.slice(0, 2).toUpperCase() : "TR";

  return (
    <div style={{ paddingBottom: "100px" }}>
      <header className="trips-header" style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
        <div>
          <p className="text-sm text-muted">반가워요, 여행자님! 👋</p>
          <h1>나의 여행들</h1>
        </div>
        <Link
          href="/mypage"
          style={{
            width: "40px",
            height: "40px",
            borderRadius: "50%",
            backgroundColor: "var(--accent)",
            color: "#ffffff",
            border: "2px solid var(--border)",
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            fontWeight: "bold",
            fontSize: "14px",
            boxShadow: "var(--shadow-sm)",
            cursor: "pointer",
            textDecoration: "none"
          }}
          aria-label="마이페이지 열기"
        >
          {userInitials}
        </Link>
      </header>

      <div className="trips-list">
        {trips.length === 0 ? (
          <div style={{ textAlign: "center", padding: "80px 24px", color: "var(--muted)" }}>
            <i className="fa-solid fa-umbrella-beach" style={{ fontSize: "48px", marginBottom: "16px", display: "block" }}></i>
            아직 생성된 여행이 없습니다.<br />우측 하단 플러스(+) 버튼을 눌러 새 여행을 시작해보세요!
          </div>
        ) : (
          trips.map((trip) => {
            const status = getTripStatus(trip.startDate, trip.endDate);
            const formattedStart = trip.startDate.replace(/-/g, ". ");
            const formattedEnd = trip.endDate.replace(/-/g, ". ");

            return (
              <Link className="card trip-card" href={`/trips/${trip.id}`} key={trip.id}>
                <span className="trip-status" style={status.style}>
                  {status.text}
                </span>
                <img
                  src={getTripImage(trip)}
                  className="trip-image"
                  alt={trip.title}
                />
                <div className="trip-content">
                  <p className="trip-date">{formattedStart} — {formattedEnd}</p>
                  <h2 className="trip-title">{trip.title}</h2>
                  <div className="member-stack">
                    <div className="avatar">JS</div>
                    <div className="avatar">HK</div>
                    <div className="avatar">YM</div>
                    <div className="text-xs text-muted" style={{ marginLeft: "12px" }}>
                      +3명 더
                    </div>
                  </div>
                </div>
              </Link>
            );
          })
        )}
      </div>

      <Link href="/trips/new" className="btn-fab" aria-label="새 여행 만들기">
        <i className="fa-solid fa-plus"></i>
      </Link>
    </div>
  );
}

