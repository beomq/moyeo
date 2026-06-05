"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  removeWishlistPlaceAction
} from "@/app/actions";
import { TripNav } from "@/components/TripNav";
import { placeCategoryLabels } from "@/lib/constants";
import { parseScheduleMeta } from "@/lib/scheduleWishlist";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";
import type { Place, ScheduleItem, ScheduleVote, Trip, TripMember } from "@/lib/types";
import { AddPlaceModal } from "./AddPlaceModal";

type WishlistClientProps = {
  readonly trip: Trip;
  readonly wishlistSchedules: readonly ScheduleItem[];
  readonly places: readonly Place[];
  readonly members: readonly TripMember[];
  readonly scheduleVotes: readonly ScheduleVote[];
};

export function WishlistClient({ trip, wishlistSchedules, places, members, scheduleVotes }: WishlistClientProps) {
  const router = useRouter();
  const [isAddOpen, setIsAddOpen] = useState(false);
  const [currentUserId, setCurrentUserId] = useState<string | null>(null);

  useEffect(() => {
    const supabase = createSupabaseBrowserClient();
    if (supabase === null) {
      return;
    }
    supabase.auth.getUser().then(({ data }) => {
      setCurrentUserId(data.user?.id ?? null);
    });
  }, []);

  const currentUserMember = members.find((m) => m.id === currentUserId);
  const isViewer = currentUserId !== null && currentUserMember?.role === "viewer";
  const isLoadingUser = currentUserId === null;

  async function handleDelete(scheduleId: string): Promise<void> {
    if (!confirm("이 장소를 삭제하시겠습니까?")) {
      return;
    }
    const formData = new FormData();
    formData.append("scheduleId", scheduleId);
    formData.append("tripId", trip.id);
    await removeWishlistPlaceAction(formData);
    router.refresh();
  }

  return (
    <div style={{ paddingBottom: "120px" }}>
      <header className="page-header glass" style={{ display: "flex", justifyContent: "space-between", alignItems: "center", padding: "16px 20px" }}>
        <h2 style={{ fontSize: "18px", fontWeight: 800, margin: 0 }}>가고싶은 장소</h2>
      </header>

      {wishlistSchedules.length === 0 ? (
        <div style={{ padding: "60px 24px", textAlign: "center" }}>
          <div style={{ width: "64px", height: "64px", borderRadius: "50%", background: "var(--accent-subtle)", color: "var(--accent)", display: "flex", alignItems: "center", justifyContent: "center", margin: "0 auto 16px", fontSize: "24px" }}>
            <i className="fa-regular fa-map"></i>
          </div>
          <h3 style={{ fontSize: "16px", fontWeight: 800, color: "var(--fg)", marginBottom: "8px" }}>가고싶은 장소가 없습니다</h3>
          <p style={{ fontSize: "13px", color: "var(--muted)", lineHeight: "1.6" }}>
            + 버튼으로 장소를 추가하고<br />팀원들과 투표해보세요!
          </p>
        </div>
      ) : (
        <div className="timeline" style={{ paddingTop: "16px" }}>
          {wishlistSchedules.map((schedule, index) => {
            const linkedPlace = schedule.placeId ? places.find((place) => place.id === schedule.placeId) : null;
            const categoryLabel = linkedPlace == null ? null : placeCategoryLabels[linkedPlace.category] ?? linkedPlace.category;
            const meta = parseScheduleMeta(schedule.description);
            const creator = members.find((m) => m.id === schedule.createdBy);

            return (
              <div key={schedule.id} className="timeline-item">
                <div className="time-node" style={{ fontSize: "11px", fontWeight: 800, color: "var(--accent)" }}>{index + 1}</div>
                <Link
                  href={`/trips/${trip.id}/schedule/${schedule.id}`}
                  className="event-card"
                  style={{
                    display: "block",
                    textDecoration: "none",
                    color: "inherit",
                    borderLeft: "none",
                    position: "relative",
                    cursor: "pointer",
                    paddingRight: "44px"
                  }}
                >
                  {/* Delete Button (Absolute Position) */}
                  {!isViewer && !isLoadingUser && (
                    <button
                      type="button"
                      onClick={(e) => {
                        e.preventDefault();
                        e.stopPropagation();
                        handleDelete(schedule.id);
                      }}
                      aria-label="가고싶은 장소 삭제"
                      style={{
                        position: "absolute",
                        top: "14px",
                        right: "12px",
                        width: "28px",
                        height: "28px",
                        borderRadius: "6px",
                        color: "var(--danger)",
                        background: "var(--bg)",
                        border: "1px solid var(--border)",
                        cursor: "pointer",
                        display: "flex",
                        alignItems: "center",
                        justifyContent: "center",
                        zIndex: 10
                      }}
                    >
                      <i className="fa-regular fa-trash-can" style={{ fontSize: "12px" }}></i>
                    </button>
                  )}

                  <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "6px" }}>
                    <span style={{ fontSize: "11px", fontWeight: 700, color: "var(--accent)", fontFamily: "var(--font-mono)" }}>
                      <i className="fa-regular fa-clock" style={{ marginRight: "4px" }}></i>미확정
                    </span>
                    <div style={{ display: "flex", gap: "6px", alignItems: "center" }}>
                      {creator && (
                        <span style={{ fontSize: "10px", fontWeight: 700, color: "var(--accent)", background: "var(--accent-subtle)", padding: "2px 7px", borderRadius: "6px" }}>
                          <i className="fa-regular fa-user" style={{ marginRight: "3px" }}></i>{creator.name}
                        </span>
                      )}
                      {categoryLabel === null ? null : (
                        <span style={{ fontSize: "10px", fontWeight: 700, color: "var(--muted)", background: "var(--bg)", padding: "2px 7px", borderRadius: "6px", border: "1px solid var(--border)" }}>
                          {categoryLabel}
                        </span>
                      )}
                    </div>
                  </div>

                  <div style={{ fontSize: "14px", fontWeight: 800, color: "var(--fg)", lineHeight: "1.3", marginBottom: "4px", paddingRight: "8px" }}>
                    {schedule.title}
                  </div>

                  {meta.memo && (
                    <div style={{ fontSize: "11px", color: "var(--muted)", overflow: "hidden", textOverflow: "ellipsis", display: "-webkit-box", WebkitLineClamp: 2, WebkitBoxOrient: "vertical", lineHeight: "1.5", maxHeight: "33px" }}>
                      {meta.memo}
                    </div>
                  )}
                </Link>
              </div>
            );
          })}
        </div>
      )}

      {isAddOpen ? (
        <AddPlaceModal
          trip={trip}
          isWishlist
          redirectTo={`/trips/${trip.id}/places`}
          onClose={() => { setIsAddOpen(false); router.refresh(); }}
        />
      ) : null}

      {/* Floating Add Button */}
      {!isViewer && !isLoadingUser && (
        <button
          onClick={() => setIsAddOpen(true)}
          className="btn-fab"
          style={{ bottom: "100px", right: "24px" }}
          aria-label="장소 추가"
        >
          <i className="fa-solid fa-plus"></i>
        </button>
      )}

      <TripNav tripId={trip.id} />
    </div>
  );
}
