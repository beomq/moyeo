"use client";

import { useState } from "react";
import { useRouter } from "next/navigation";
import type { Trip, Place, TripMember, PlaceVote } from "@/lib/types";
import {
  voteOnWishlistAction,
  removeWishlistPlaceAction,
  addWishlistToScheduleAction,
} from "@/app/actions";
import { TripNav } from "@/components/TripNav";
import { AddPlaceModal } from "./AddPlaceModal";
import { placeCategoryLabels, type PlaceCategory } from "@/lib/constants";

type WishlistClientProps = {
  readonly trip: Trip;
  readonly places: readonly Place[];
  readonly allPlaces: readonly Place[];
  readonly members: readonly TripMember[];
  readonly initialVotes: readonly PlaceVote[];
};

export function WishlistClient({ trip, places, members, initialVotes }: WishlistClientProps) {
  const router = useRouter();
  const [votes] = useState<PlaceVote[]>([...initialVotes]);
  const [isAddOpen, setIsAddOpen] = useState(false);

  // 일정에 추가 모달 상태
  const [scheduleModal, setScheduleModal] = useState<{ place: Place } | null>(null);
  const [schedDate, setSchedDate] = useState(trip.startDate);
  const [schedTime, setSchedTime] = useState("");
  const [isScheduling, setIsScheduling] = useState(false);

  function getVotesForPlace(placeId: string) {
    const placeVotes = votes.filter(v => v.placeId === placeId);
    return {
      good: placeVotes.filter(v => v.vote).length,
      bad: placeVotes.filter(v => !v.vote).length,
      myVote: placeVotes.find(v => v.userId === members[0]?.id)?.vote
    };
  }

  async function handleVote(placeId: string, vote: boolean) {
    const fd = new FormData();
    fd.append("placeId", placeId);
    fd.append("tripId", trip.id);
    fd.append("vote", String(vote));
    await voteOnWishlistAction(fd);
    router.refresh();
  }

  async function handleDelete(placeId: string) {
    if (!confirm("이 장소를 삭제하시겠습니까?")) return;
    const fd = new FormData();
    fd.append("placeId", placeId);
    fd.append("tripId", trip.id);
    await removeWishlistPlaceAction(fd);
    router.refresh();
  }

  async function handleSchedule(e: React.FormEvent) {
    e.preventDefault();
    if (!scheduleModal) return;
    setIsScheduling(true);
    const fd = new FormData();
    fd.append("placeId", scheduleModal.place.id);
    fd.append("tripId", trip.id);
    fd.append("placeName", scheduleModal.place.name);
    fd.append("date", schedDate);
    fd.append("time", schedTime);
    await addWishlistToScheduleAction(fd);
    setScheduleModal(null);
    setIsScheduling(false);
    router.refresh();
  }

  function getDates() {
    const dates: string[] = [];
    const start = new Date(trip.startDate);
    const end = new Date(trip.endDate);
    const curr = new Date(start);
    while (curr <= end) {
      dates.push(curr.toISOString().split("T")[0]!);
      curr.setDate(curr.getDate() + 1);
    }
    return dates;
  }

  const tripDates = getDates();

  function extractLinks(memo: string): string[] {
    return memo.match(/(https?:\/\/[^\s]+)/g) ?? [];
  }

  function isYoutube(url: string) {
    return url.includes("youtube.com") || url.includes("youtu.be");
  }

  return (
    <div style={{ paddingBottom: "120px" }}>
      <header className="page-header glass" style={{ display: "flex", justifyContent: "space-between", alignItems: "center", padding: "16px 20px" }}>
        <h2 style={{ fontSize: "18px", fontWeight: 800, margin: 0 }}>가고싶은 장소</h2>
        <button
          onClick={() => setIsAddOpen(true)}
          style={{ fontSize: "13px", fontWeight: 800, color: "var(--accent)", padding: "6px 14px", background: "var(--accent-subtle)", borderRadius: "10px", border: "none", cursor: "pointer" }}
        >
          + 추가
        </button>
      </header>

      {places.length === 0 ? (
        <div style={{ padding: "60px 24px", textAlign: "center" }}>
          <div style={{ fontSize: "48px", marginBottom: "16px" }}>🗺️</div>
          <h3 style={{ fontSize: "16px", fontWeight: 800, color: "var(--fg)", marginBottom: "8px" }}>가고싶은 장소가 없습니다</h3>
          <p style={{ fontSize: "13px", color: "var(--muted)", lineHeight: "1.6" }}>
            오른쪽 위 + 버튼으로<br />장소를 추가하고 투표해보세요!
          </p>
        </div>
      ) : (
        <div style={{ padding: "16px" }}>
          {places.map(place => {
            const { good, bad, myVote } = getVotesForPlace(place.id);
            const links = extractLinks(place.memo);
            const memoText = place.memo
              .replace(/^\[coverImage:[^\]]+\]\n?/, "")
              .replace(/(https?:\/\/[^\s]+)/g, "")
              .trim();
            const label = placeCategoryLabels[place.category as PlaceCategory] ?? place.category;

            return (
              <div key={place.id} className="card" style={{ marginBottom: "12px", padding: "16px", borderRadius: "18px" }}>
                {/* 헤더 */}
                <div style={{ display: "flex", justifyContent: "space-between", alignItems: "flex-start", marginBottom: "8px" }}>
                  <div>
                    <span style={{ fontSize: "16px", fontWeight: 800, color: "var(--fg)" }}>{place.name}</span>
                    <span style={{ marginLeft: "8px", fontSize: "10px", fontWeight: 700, color: "var(--muted)", background: "var(--bg)", padding: "2px 8px", borderRadius: "6px", border: "1px solid var(--border)" }}>
                      {label}
                    </span>
                  </div>
                  <button
                    onClick={() => handleDelete(place.id)}
                    style={{ color: "var(--muted)", fontSize: "13px", background: "none", border: "none", cursor: "pointer", padding: "2px 6px" }}
                  >
                    <i className="fa-regular fa-trash-can"></i>
                  </button>
                </div>

                {memoText && (
                  <p style={{ fontSize: "12px", color: "var(--muted)", marginBottom: "8px", lineHeight: "1.5" }}>
                    {memoText}
                  </p>
                )}

                {links.length > 0 && (
                  <div style={{ display: "flex", gap: "6px", flexWrap: "wrap", marginBottom: "10px" }}>
                    {links.map((url, i) => (
                      <a key={i} href={url} target="_blank" rel="noopener noreferrer"
                        style={{ fontSize: "11px", fontWeight: 700, color: "var(--accent)", background: "var(--accent-subtle)", padding: "4px 10px", borderRadius: "8px", textDecoration: "none" }}>
                        <i className={`fa-brands ${isYoutube(url) ? "fa-youtube" : "fa-safari"}`} style={{ marginRight: "4px" }}></i>
                        {isYoutube(url) ? "유튜브" : "링크"}
                      </a>
                    ))}
                  </div>
                )}

                {/* 투표 */}
                <div style={{ display: "flex", gap: "8px", alignItems: "center", marginBottom: "10px" }}>
                  <button onClick={() => handleVote(place.id, true)}
                    style={{ padding: "6px 14px", borderRadius: "10px", fontSize: "12px", fontWeight: 800, border: "none", cursor: "pointer",
                      background: myVote === true ? "var(--accent)" : "var(--bg)", color: myVote === true ? "white" : "var(--fg)", transition: "all 0.15s" }}>
                    👍 {good}
                  </button>
                  <button onClick={() => handleVote(place.id, false)}
                    style={{ padding: "6px 14px", borderRadius: "10px", fontSize: "12px", fontWeight: 800, border: "none", cursor: "pointer",
                      background: myVote === false ? "var(--danger)" : "var(--bg)", color: myVote === false ? "white" : "var(--fg)", transition: "all 0.15s" }}>
                    👎 {bad}
                  </button>
                  <div style={{ marginLeft: "auto", display: "flex", gap: "6px", flexWrap: "wrap" }}>
                    {votes.filter(v => v.placeId === place.id).map(v => {
                      const m = members.find(mem => mem.id === v.userId);
                      return (
                        <span key={v.id} style={{ fontSize: "10px", color: "var(--muted)", fontWeight: 600 }}>
                          {m?.name ?? "멤버"} {v.vote ? "👍" : "👎"}
                        </span>
                      );
                    })}
                  </div>
                </div>

                {/* 일정에 추가 버튼 */}
                <button
                  onClick={() => { setScheduleModal({ place }); setSchedDate(trip.startDate); setSchedTime(""); }}
                  style={{ width: "100%", padding: "8px", borderRadius: "10px", fontSize: "12px", fontWeight: 800,
                    background: "var(--secondary-subtle)", color: "var(--secondary)", border: "none", cursor: "pointer" }}>
                  <i className="fa-solid fa-calendar-plus" style={{ marginRight: "6px" }}></i>일정에 추가
                </button>
              </div>
            );
          })}
        </div>
      )}

      {/* AddPlaceModal — 기존 장소 검색/추가 UI 재사용, is_wishlist=true */}
      {isAddOpen && (
        <AddPlaceModal
          trip={trip}
          isWishlist
          redirectTo={`/trips/${trip.id}/places`}
          onClose={() => { setIsAddOpen(false); router.refresh(); }}
        />
      )}

      {/* 일정에 추가 모달 */}
      {scheduleModal && (
        <div style={{ position: "fixed", inset: 0, background: "rgba(0,0,0,0.5)", zIndex: 100, display: "flex", alignItems: "flex-end" }}
          onClick={() => setScheduleModal(null)}>
          <div style={{ width: "100%", background: "var(--surface)", borderRadius: "24px 24px 0 0", padding: "24px 20px 0", maxHeight: "80vh", overflowY: "auto" }}
            onClick={e => e.stopPropagation()}>
            <h3 style={{ fontSize: "16px", fontWeight: 800, marginBottom: "4px" }}>일정에 추가</h3>
            <p style={{ fontSize: "13px", color: "var(--muted)", marginBottom: "16px" }}>{scheduleModal.place.name}</p>
            <form onSubmit={handleSchedule}>
              <div style={{ marginBottom: "12px" }}>
                <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>날짜</label>
                <select value={schedDate} onChange={e => setSchedDate(e.target.value)}
                  style={{ width: "100%", padding: "10px 12px", borderRadius: "10px", border: "1px solid var(--border)", fontSize: "14px", background: "var(--bg)", color: "var(--fg)" }}>
                  {tripDates.map(d => {
                    const dt = new Date(d + "T00:00:00");
                    const label = `${dt.getMonth()+1}/${dt.getDate()} (${["일","월","화","수","목","금","토"][dt.getDay()]})`;
                    return <option key={d} value={d}>{label}</option>;
                  })}
                </select>
              </div>
              <div style={{ marginBottom: "16px" }}>
                <label style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", display: "block", marginBottom: "4px" }}>시간 (선택)</label>
                <input type="time" value={schedTime} onChange={e => setSchedTime(e.target.value)}
                  style={{ width: "100%", padding: "10px 12px", borderRadius: "10px", border: "1px solid var(--border)", fontSize: "14px", background: "var(--bg)", color: "var(--fg)" }} />
              </div>
              <div style={{ display: "flex", gap: "8px", paddingBottom: "env(safe-area-inset-bottom, 24px)", marginBottom: "24px" }}>
                <button type="button" onClick={() => setScheduleModal(null)} className="btn-secondary" style={{ flex: 1, padding: "12px" }}>취소</button>
                <button type="submit" disabled={isScheduling} className="btn-primary" style={{ flex: 2, padding: "12px" }}>
                  {isScheduling ? "추가 중..." : "일정 추가"}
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
