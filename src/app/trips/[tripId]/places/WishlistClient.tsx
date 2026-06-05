"use client";

import { useEffect, useMemo, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import {
  addWishlistToScheduleAction,
  removeWishlistPlaceAction,
  voteOnWishlistScheduleAction
} from "@/app/actions";
import { TripNav } from "@/components/TripNav";
import { placeCategoryLabels } from "@/lib/constants";
import { parseScheduleMeta, summarizeScheduleVotes } from "@/lib/scheduleWishlist";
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

function tripDateOptions(startDate: string, endDate: string): readonly string[] {
  const dates: string[] = [];
  const start = new Date(`${startDate}T00:00:00`);
  const end = new Date(`${endDate}T00:00:00`);
  const current = new Date(start);
  while (Number.isFinite(current.getTime()) && current <= end && dates.length < 366) {
    dates.push(current.toISOString().slice(0, 10));
    current.setDate(current.getDate() + 1);
  }
  return dates.length === 0 ? [startDate] : dates;
}

function tripDateLabel(date: string): string {
  const parsed = new Date(`${date}T00:00:00`);
  const weekday = ["일", "월", "화", "수", "목", "금", "토"][parsed.getDay()] ?? "";
  return `${parsed.getMonth() + 1}/${parsed.getDate()} (${weekday})`;
}

export function WishlistClient({ trip, wishlistSchedules, places, members, scheduleVotes }: WishlistClientProps) {
  const router = useRouter();
  const tripDates = useMemo(() => tripDateOptions(trip.startDate, trip.endDate), [trip.endDate, trip.startDate]);
  const [isAddOpen, setIsAddOpen] = useState(false);
  const [confirmModal, setConfirmModal] = useState<{ readonly schedule: ScheduleItem } | null>(null);
  const [confirmDate, setConfirmDate] = useState(trip.startDate);
  const [confirmTime, setConfirmTime] = useState("");
  const [isConfirming, setIsConfirming] = useState(false);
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

  async function handleVote(scheduleId: string, vote: boolean): Promise<void> {
    const formData = new FormData();
    formData.append("scheduleId", scheduleId);
    formData.append("tripId", trip.id);
    formData.append("vote", String(vote));
    await voteOnWishlistScheduleAction(formData);
    router.refresh();
  }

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

  async function handleConfirm(event: React.FormEvent): Promise<void> {
    event.preventDefault();
    if (confirmModal === null) {
      return;
    }

    setIsConfirming(true);
    try {
      const formData = new FormData();
      formData.append("scheduleId", confirmModal.schedule.id);
      formData.append("tripId", trip.id);
      formData.append("date", confirmDate);
      formData.append("time", confirmTime);
      await addWishlistToScheduleAction(formData);
      setConfirmModal(null);
      router.refresh();
    } finally {
      setIsConfirming(false);
    }
  }

  return (
    <div style={{ paddingBottom: "120px" }}>
      <header className="page-header glass" style={{ display: "flex", justifyContent: "space-between", alignItems: "center", padding: "16px 20px" }}>
        <h2 style={{ fontSize: "18px", fontWeight: 800, margin: 0 }}>가고싶은 장소</h2>
        <button type="button" onClick={() => setIsAddOpen(true)} style={{ fontSize: "13px", fontWeight: 800, color: "var(--accent)", padding: "6px 14px", background: "var(--accent-subtle)", borderRadius: "10px", border: "none", cursor: "pointer" }}>
          + 추가
        </button>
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
            const voteSummary = summarizeScheduleVotes(scheduleVotes, schedule.id, currentUserId);

            return (
              <div key={schedule.id} className="timeline-item">
                <div className="time-node" style={{ fontSize: "11px", fontWeight: 800, color: "var(--accent)" }}>{index + 1}</div>
                <div className="event-card" style={{ display: "block", textDecoration: "none", color: "inherit", borderLeft: "none", position: "relative" }}>
                  <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", marginBottom: "4px" }}>
                    <span style={{ fontSize: "11px", fontWeight: 700, color: "var(--accent)", fontFamily: "var(--font-mono)" }}>
                      <i className="fa-regular fa-clock" style={{ marginRight: "4px" }}></i>미확정
                    </span>
                    {categoryLabel === null ? null : (
                      <span style={{ fontSize: "10px", fontWeight: 700, color: "var(--muted)", background: "var(--bg)", padding: "2px 7px", borderRadius: "6px", border: "1px solid var(--border)" }}>
                        {categoryLabel}
                      </span>
                    )}
                  </div>

                  <div style={{ fontSize: "14px", fontWeight: 800, color: "var(--fg)", lineHeight: "1.3", marginBottom: "3px" }}>
                    {schedule.title}
                  </div>

                  <div style={{ fontSize: "11px", color: "var(--muted)", height: "16px", overflow: "hidden", marginBottom: "6px", lineHeight: "16px" }}>
                    {meta.memo}
                  </div>

                  <div style={{ height: "20px", display: "flex", gap: "6px", alignItems: "center", marginBottom: "8px" }}>
                    {meta.links.map((link, linkIndex) => (
                      <a key={`${link.url}-${linkIndex}`} href={link.url} target="_blank" rel="noopener noreferrer" style={{ fontSize: "10px", padding: "2px 7px", background: "var(--accent-subtle)", color: "var(--accent)", borderRadius: "6px", fontWeight: 700, textDecoration: "none" }}>
                        <i className={link.type === "youtube" ? "fa-brands fa-youtube" : "fa-solid fa-blog"} style={{ marginRight: "4px" }}></i>
                        {link.type === "youtube" ? "유튜브" : "블로그"}
                      </a>
                    ))}
                  </div>

                  <div style={{ display: "flex", justifyContent: "space-between", alignItems: "center", gap: "8px", marginBottom: "10px" }}>
                    <div style={{ display: "flex", gap: "6px", alignItems: "center" }}>
                      <button type="button" onClick={() => handleVote(schedule.id, true)} style={{ padding: "6px 10px", borderRadius: "10px", fontSize: "12px", fontWeight: 800, border: "none", cursor: "pointer", background: voteSummary.myVote === true ? "var(--accent)" : "var(--bg)", color: voteSummary.myVote === true ? "white" : "var(--fg)", transition: "all 0.15s" }}>
                        <i className="fa-solid fa-thumbs-up" style={{ marginRight: "5px" }}></i>{voteSummary.up}
                      </button>
                      <button type="button" onClick={() => handleVote(schedule.id, false)} style={{ padding: "6px 10px", borderRadius: "10px", fontSize: "12px", fontWeight: 800, border: "none", cursor: "pointer", background: voteSummary.myVote === false ? "var(--danger)" : "var(--bg)", color: voteSummary.myVote === false ? "white" : "var(--fg)", transition: "all 0.15s" }}>
                        <i className="fa-solid fa-thumbs-down" style={{ marginRight: "5px" }}></i>{voteSummary.down}
                      </button>
                    </div>
                    <div style={{ display: "flex", gap: "4px", flexWrap: "wrap", justifyContent: "flex-end", minWidth: 0 }}>
                      {voteSummary.votes.map((vote) => {
                        const member = members.find((candidate) => candidate.id === vote.userId);
                        return (
                          <span key={vote.id} style={{ fontSize: "10px", color: "var(--muted)", fontWeight: 600, whiteSpace: "nowrap" }}>
                            {member?.name ?? "멤버"} <i className={vote.vote ? "fa-solid fa-thumbs-up" : "fa-solid fa-thumbs-down"}></i>
                          </span>
                        );
                      })}
                    </div>
                  </div>

                  <div style={{ display: "flex", gap: "6px", alignItems: "center" }}>
                    <Link href={`/trips/${trip.id}/schedule/${schedule.id}`} style={{ flex: 1, padding: "8px", borderRadius: "10px", fontSize: "12px", fontWeight: 800, textAlign: "center", color: "var(--accent)", background: "var(--accent-subtle)", textDecoration: "none" }}>
                      전체 보기
                    </Link>
                    <button type="button" onClick={() => { setConfirmModal({ schedule }); setConfirmDate(trip.startDate); setConfirmTime(""); }} style={{ flex: 1.4, padding: "8px", borderRadius: "10px", fontSize: "12px", fontWeight: 800, background: "var(--secondary-subtle)", color: "var(--secondary)", border: "none", cursor: "pointer" }}>
                      <i className="fa-solid fa-calendar-check" style={{ marginRight: "6px" }}></i>일정 확정
                    </button>
                    <button type="button" onClick={() => handleDelete(schedule.id)} aria-label="가고싶은 장소 삭제" style={{ width: "36px", height: "36px", borderRadius: "10px", color: "var(--danger)", background: "var(--bg)", border: "none", cursor: "pointer", flexShrink: 0 }}>
                      <i className="fa-regular fa-trash-can"></i>
                    </button>
                  </div>
                </div>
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

      {confirmModal === null ? null : (
        <div style={{ position: "fixed", inset: 0, background: "rgba(0,0,0,0.5)", zIndex: 100, display: "flex", alignItems: "flex-end" }} onClick={() => setConfirmModal(null)}>
          <div style={{ width: "100%", background: "var(--surface)", borderRadius: "24px 24px 0 0", padding: "24px 20px 0", maxHeight: "80vh", overflowY: "auto" }} onClick={(event) => event.stopPropagation()}>
            <h3 style={{ fontSize: "16px", fontWeight: 800, marginBottom: "4px" }}>일정으로 확정</h3>
            <p style={{ fontSize: "13px", color: "var(--muted)", marginBottom: "16px" }}>{confirmModal.schedule.title}</p>
            <form onSubmit={handleConfirm}>
              <div style={{ marginBottom: "12px" }}>
                <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>날짜</label>
                <select value={confirmDate} onChange={(event) => setConfirmDate(event.target.value)} style={{ width: "100%", padding: "10px 12px", borderRadius: "10px", border: "1px solid var(--border)", fontSize: "14px", background: "var(--bg)", color: "var(--fg)" }}>
                  {tripDates.map((date) => (
                    <option key={date} value={date}>{tripDateLabel(date)}</option>
                  ))}
                </select>
              </div>
              <div style={{ marginBottom: "16px" }}>
                <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>시간 (선택)</label>
                <input type="time" value={confirmTime} onChange={(event) => setConfirmTime(event.target.value)} style={{ width: "100%", padding: "10px 12px", borderRadius: "10px", border: "1px solid var(--border)", fontSize: "14px", background: "var(--bg)", color: "var(--fg)" }} />
              </div>
              <div style={{ display: "flex", gap: "8px", paddingBottom: "env(safe-area-inset-bottom, 24px)", marginBottom: "16px" }}>
                <button type="button" onClick={() => setConfirmModal(null)} className="btn-secondary" style={{ flex: 1, padding: "12px" }}>취소</button>
                <button type="submit" disabled={isConfirming} className="btn-primary" style={{ flex: 2, padding: "12px" }}>
                  {isConfirming ? "확정 중..." : "일정 확정"}
                </button>
              </div>
            </form>
          </div>
        </div>
      )}

      <TripNav tripId={trip.id} />
    </div>
  );
}
