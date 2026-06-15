"use client";

import { useState, useEffect } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";
import { updateProfileAction } from "@/app/actions";
import { NotificationBell } from "@/components/NotificationBell";
import type { Trip, TripMember } from "@/lib/types";

type TripWithMembers = Trip & {
  readonly members: readonly TripMember[];
};

type TripsClientProps = {
  readonly trips: readonly TripWithMembers[];
};

export function TripsClient({ trips }: TripsClientProps) {
  const router = useRouter();
  const [userEmail, setUserEmail] = useState<string | null>(null);

  // Profile Onboarding states
  const [showOnboarding, setShowOnboarding] = useState(false);
  const [profileName, setProfileName] = useState("");
  const [profileAvatarUrl, setProfileAvatarUrl] = useState("");
  const [isSaving, setIsSaving] = useState(false);
  const [errorMessage, setErrorMessage] = useState("");

  useEffect(() => {
    async function checkUserProfile() {
      const supabase = createSupabaseBrowserClient();
      if (supabase !== null) {
        const { data: { user } } = await supabase.auth.getUser();
        if (user) {
          setUserEmail(user.email ?? "여행자");

          // Fetch profile details
          const { data: profile } = await supabase
            .from("profiles")
            .select("*")
            .eq("id", user.id)
            .single();

          if (profile) {
            // If nickname (name) is missing, empty, or equals email format, trigger onboarding
            const isNameEmptyOrEmail = !profile.name || profile.name.trim() === "" || profile.name.includes("@");
            if (isNameEmptyOrEmail) {
              setShowOnboarding(true);
            }
          }
        }
      }
    }
    checkUserProfile();
  }, []);

  async function handleOnboardingSubmit(e: React.FormEvent<HTMLFormElement>) {
    e.preventDefault();
    if (!profileName.trim()) {
      setErrorMessage("표시 이름을 입력해주세요.");
      return;
    }
    setIsSaving(true);
    setErrorMessage("");

    const formData = new FormData(e.currentTarget);
    try {
      await updateProfileAction(formData);
      setShowOnboarding(false);
      router.refresh();
    } catch (err: any) {
      console.error("프로필 등록 실패:", err);
      setErrorMessage(err?.message || "프로필 저장에 실패했습니다.");
    } finally {
      setIsSaving(false);
    }
  }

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

  return (
    <div style={{ paddingBottom: "100px" }}>
      <header className="trips-header" style={{ display: "flex", justifyContent: "space-between", alignItems: "center" }}>
        <div>
          <p className="text-sm text-muted">반가워요, 여행자님! 👋</p>
          <h1>나의 여행들</h1>
        </div>
        <div style={{ display: "flex", alignItems: "center", gap: "10px" }}>
          <NotificationBell />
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
        </div>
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

      {/* PROFILE ONBOARDING MODAL */}
      {showOnboarding && (
        <div style={{
          position: "fixed",
          inset: 0,
          backgroundColor: "rgba(0, 0, 0, 0.4)",
          backdropFilter: "blur(10px)",
          zIndex: 3000,
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          padding: "20px"
        }}>
          <div
            className="mobile-frame"
            style={{
              background: "var(--bg)",
              width: "100%",
              maxWidth: "340px",
              borderRadius: "28px",
              padding: "28px 24px",
              boxShadow: "0 20px 50px rgba(0,0,0,0.3)",
              textAlign: "center",
              border: "1px solid var(--border)",
              boxSizing: "border-box"
            }}
          >
            <div style={{
              width: "56px",
              height: "56px",
              borderRadius: "50%",
              backgroundColor: "var(--accent-subtle)",
              color: "var(--accent)",
              display: "flex",
              alignItems: "center",
              justifyContent: "center",
              margin: "0 auto 16px",
              fontSize: "24px"
            }}>
              <i className="fa-solid fa-user-gear"></i>
            </div>
            
            <h2 style={{ fontSize: "20px", fontWeight: 900, marginBottom: "8px" }}>프로필 등록</h2>
            <p style={{ fontSize: "12px", color: "var(--muted)", lineHeight: "1.5", marginBottom: "20px" }}>
              동행들이 서로를 쉽게 알아볼 수 있도록<br />표시 이름과 사진을 등록해주세요!
            </p>

            <form onSubmit={handleOnboardingSubmit} style={{ display: "grid", gap: "16px", textAlign: "left" }}>
              <input type="hidden" name="fallbackAvatarUrl" value="" />
              <input type="hidden" name="deleteAvatar" value="false" />

              {/* Avatar Preview */}
              <div style={{ display: "flex", justifyContent: "center", marginBottom: "4px" }}>
                <div style={{
                  width: "72px",
                  height: "72px",
                  borderRadius: "50%",
                  backgroundColor: "var(--accent-subtle)",
                  color: "var(--accent)",
                  display: "flex",
                  alignItems: "center",
                  justifyContent: "center",
                  fontSize: "20px",
                  fontWeight: 900,
                  overflow: "hidden",
                  border: "2px solid var(--border)",
                  boxShadow: "var(--shadow-sm)"
                }}>
                  {profileAvatarUrl ? (
                    <img src={profileAvatarUrl} alt="미리보기" style={{ width: "100%", height: "100%", objectFit: "cover" }} />
                  ) : (
                    profileName.trim().slice(0, 2).toUpperCase() || "TR"
                  )}
                </div>
              </div>

              {/* Name Input */}
              <div className="input-group" style={{ display: "grid", gap: "4px" }}>
                <label style={{ fontSize: "11px", color: "var(--muted)", fontWeight: 800, display: "block" }}>
                  표시 이름 (최대 2글자)
                </label>
                <input
                  name="name"
                  type="text"
                  required
                  value={profileName}
                  maxLength={2}
                  onChange={(e) => setProfileName(e.target.value.slice(0, 2))}
                  placeholder="예: 민수, 지은"
                  style={{ padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%", backgroundColor: "var(--surface)", fontSize: "13px", boxSizing: "border-box" }}
                />
              </div>

              {/* Avatar File Input */}
              <div className="input-group" style={{ display: "grid", gap: "4px" }}>
                <label style={{ fontSize: "11px", color: "var(--muted)", fontWeight: 800, display: "block" }}>
                  프로필 사진 등록 (선택)
                </label>
                <input
                  name="avatarFile"
                  type="file"
                  accept="image/*"
                  onChange={(e) => {
                    const file = e.target.files?.[0];
                    if (file) {
                      const previewUrl = URL.createObjectURL(file);
                      setProfileAvatarUrl(previewUrl);
                    }
                  }}
                  style={{ padding: "10px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%", backgroundColor: "var(--surface)", fontSize: "12px", boxSizing: "border-box" }}
                />
              </div>

              {errorMessage && (
                <p style={{ margin: 0, fontSize: "11px", color: "var(--danger)", textAlign: "center" }}>
                  {errorMessage}
                </p>
              )}

              <button
                type="submit"
                className="btn-primary"
                disabled={isSaving}
                style={{ width: "100%", padding: "14px", borderRadius: "12px", fontSize: "14px", fontWeight: 800, opacity: isSaving ? 0.7 : 1, cursor: "pointer", border: "none", marginTop: "8px" }}
              >
                {isSaving ? "저장 중..." : "등록 완료 및 시작하기"}
              </button>
            </form>
          </div>
        </div>
      )}
    </div>
  );
}

