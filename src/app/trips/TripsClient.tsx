"use client";

import { useState, useEffect } from "react";
import Link from "next/link";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";
import type { Trip, TripMember } from "@/lib/types";

type TripWithMembers = Trip & {
  readonly members: readonly TripMember[];
};

type TripsClientProps = {
  readonly trips: readonly TripWithMembers[];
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

  function getTripImage(trip: Trip): string | null {
    try {
      if (trip.description && trip.description.startsWith("{")) {
        const parsed = JSON.parse(trip.description);
        if (parsed.coverImageUrl) return parsed.coverImageUrl;
      }
    } catch {
      // Fallback
    }

    return null;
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
          prefetch={false}
          style={{
            width: "40px",
            height: "40px",
            borderRadius: "50%",
            backgroundColor: "var(--accent-subtle)",
            color: "var(--accent)",
            border: "1px solid var(--border)",
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            boxShadow: "var(--shadow-sm)",
            cursor: "pointer",
            textDecoration: "none"
          }}
          aria-label="마이페이지 열기"
        >
          <i className="fa-solid fa-user" style={{ fontSize: "16px" }}></i>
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

            const imageUrl = getTripImage(trip);

            return (
              <Link className="card trip-card" href={`/trips/${trip.id}`} key={trip.id}>
                <span className="trip-status" style={status.style}>
                  {status.text}
                </span>
                {imageUrl ? (
                  <img
                    src={imageUrl}
                    className="trip-image"
                    alt={trip.title}
                  />
                ) : (
                  <div
                    className="trip-image"
                    style={{
                      background: "linear-gradient(135deg, var(--accent) 0%, var(--secondary) 100%)",
                      display: "flex",
                      alignItems: "center",
                      justifyContent: "center",
                      color: "white",
                      fontSize: "36px"
                    }}
                  >
                    <i className="fa-solid fa-plane-departure" style={{ opacity: 0.8 }}></i>
                  </div>
                )}
                <div className="trip-content">
                  <p className="trip-date">{formattedStart} — {formattedEnd}</p>
                  <h2 className="trip-title">{trip.title}</h2>
                  <div className="member-stack">
                    {trip.members.slice(0, 3).map((member, idx) => {
                      const initials = member.name.slice(0, 2).toUpperCase();
                      return (
                        <div className="avatar" key={member.id} title={member.name} style={{ overflow: "hidden", zIndex: 3 - idx, position: "relative" }}>
                          {member.avatarUrl ? (
                            <img src={member.avatarUrl} alt={member.name} style={{ width: "100%", height: "100%", objectFit: "cover" }} />
                          ) : (
                            initials
                          )}
                        </div>
                      );
                    })}
                    {trip.members.length > 3 && (
                      <div className="text-xs text-muted" style={{ marginLeft: "12px" }}>
                        +{trip.members.length - 3}명 더
                      </div>
                    )}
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

