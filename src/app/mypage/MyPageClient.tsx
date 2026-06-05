"use client";

import { useState, useEffect } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";
import { updateProfileAction } from "@/app/actions";
import { withdrawUserAction } from "@/app/deleteActions";
import { CustomDialog } from "@/components/CustomDialog";
import { getPushSubscriptionState, subscribeUserToPush, unsubscribeUserFromPush } from "@/lib/push";

type CompanionInfo = {
  name: string;
  count: number;
  trips: string[];
};

type MyPageClientProps = {
  readonly totalTrips: number;
  readonly totalSpending: number;
  readonly categorySpending: Record<string, number>;
  readonly companions: readonly CompanionInfo[];
  readonly currentProfile: {
    readonly id: string;
    readonly email: string;
    readonly name: string | null;
    readonly avatarUrl: string | null;
  } | null;
};

export function MyPageClient({
  totalTrips,
  totalSpending,
  categorySpending,
  companions,
  currentProfile
}: MyPageClientProps) {
  const router = useRouter();
  const [userEmail, setUserEmail] = useState<string | null>(currentProfile?.email ?? null);
  const [profileName, setProfileName] = useState(currentProfile?.name ?? "");
  const [profileAvatarUrl, setProfileAvatarUrl] = useState(currentProfile?.avatarUrl ?? "");
  const [isAvatarDeleted, setIsAvatarDeleted] = useState(false);
  const [profileMessage, setProfileMessage] = useState("");
  const [isProfileSaving, setIsProfileSaving] = useState(false);
  const [isLogoutConfirmOpen, setIsLogoutConfirmOpen] = useState(false);
  const [isWithdrawConfirmOpen, setIsWithdrawConfirmOpen] = useState(false);
  const [isWithdrawing, setIsWithdrawing] = useState(false);
  const [mounted, setMounted] = useState(false);

  async function handleWithdraw() {
    setIsWithdrawConfirmOpen(false);
    setIsWithdrawing(true);
    try {
      const res = await withdrawUserAction();
      if (res.success) {
        window.location.href = "/login";
      } else {
        console.error("탈퇴 실패:", res.error);
        alert(`탈퇴 처리에 실패했습니다:\n${res.error || "알 수 없는 오류"}`);
        setIsWithdrawing(false);
      }
    } catch (err: any) {
      console.error("탈퇴 예외 발생:", err);
      alert(`탈퇴 처리 중 오류가 발생했습니다:\n${err.message || "네트워크 오류"}`);
      setIsWithdrawing(false);
    }
  }

  const [pushEnabled, setPushEnabled] = useState(false);
  const [pushSupported, setPushSupported] = useState(true);

  useEffect(() => {
    async function checkPushState() {
      if (typeof window !== "undefined" && "PushManager" in window) {
        const state = await getPushSubscriptionState();
        setPushEnabled(state.hasSubscription);
      } else {
        setPushSupported(false);
      }
    }
    checkPushState();
  }, []);

  async function handlePushToggle() {
    if (pushEnabled) {
      const success = await unsubscribeUserFromPush();
      if (success) {
        setPushEnabled(false);
      } else {
        alert("알림 구독 해제에 실패했습니다.");
      }
    } else {
      const success = await subscribeUserToPush();
      if (success) {
        setPushEnabled(true);
      } else {
        alert("알림 구독에 실패했습니다. (알림 권한 허용이 필요합니다)");
      }
    }
  }

  useEffect(() => {
    async function fetchUser() {
      const supabase = createSupabaseBrowserClient();
      if (supabase !== null) {
        const { data: { user } } = await supabase.auth.getUser();
        if (user && userEmail === null) {
          setUserEmail(user.email ?? "여행자");
        }
      }
    }
    fetchUser();
    setMounted(true);
  }, [userEmail]);



  async function handleLogout() {
    setIsLogoutConfirmOpen(false);
    const supabase = createSupabaseBrowserClient();
    if (supabase !== null) {
      await supabase.auth.signOut();
    }
    router.push("/login");
  }

  async function handleProfileSubmit(formData: FormData) {
    setIsProfileSaving(true);
    setProfileMessage("");
    try {
      await updateProfileAction(formData);
      setProfileMessage("프로필이 저장되었습니다.");
      router.refresh();
    } catch (error: any) {
      console.error("프로필 저장 실패:", error);
      const errMsg = error?.message || "알 수 없는 에러가 발생했습니다.";
      setProfileMessage(`프로필 저장에 실패했습니다: ${errMsg}`);
    } finally {
      setIsProfileSaving(false);
    }
  }

  // Get percentage for each category
  const categoriesList = Object.entries(categorySpending)
    .map(([category, amount]) => {
      const percentage = totalSpending > 0 ? Math.round((amount / totalSpending) * 100) : 0;
      return { category, amount, percentage };
    })
    .sort((a, b) => b.amount - a.amount);

  const trimmedProfileName = profileName.trim();
  const displayName = trimmedProfileName || userEmail?.split("@")[0] || "여행자";
  const userInitials = displayName.slice(0, 2).toUpperCase();

  // Filter out own dummy member names from display list for readability if needed
  const displayCompanions = companions.filter((c) => c.name !== userEmail && c.name !== displayName && c.name !== "여행자");

  const categoryColors: Record<string, string> = {
    식비: "#ef4444",      // Reddish
    쇼핑: "#10b981",     // Greenish
    교통: "#3b82f6",     // Blueish
    숙박: "#ec4899",     // Purple/Pink
    기타: "var(--muted)"
  };

  return (
    <div style={{ paddingBottom: "60px", minHeight: "100vh", backgroundColor: "var(--bg)" }}>
      {/* Unified Common Header without back link since My Page is a root settings view, but a back arrow to trips list is helpful */}
      <header className="page-header glass" style={{ display: "flex", alignItems: "center", padding: "16px 20px" }}>
        <Link href="/trips" prefetch={false} style={{ color: "var(--fg)", fontSize: "16px", textDecoration: "none" }} aria-label="나의 여행들로 돌아가기">
          <i className="fa-solid fa-chevron-left" style={{ marginRight: "8px" }}></i>
        </Link>
        <h2 style={{ fontSize: "18px", fontWeight: 800, margin: 0 }}>마이페이지</h2>
      </header>

      <div style={{ padding: "20px", maxWidth: "480px", margin: "0 auto" }}>
        
        {/* User Card */}
        <div className="card" style={{ padding: "24px", borderRadius: "24px", textAlign: "center", marginBottom: "20px", border: "1px solid var(--border)", boxShadow: "var(--shadow-sm)" }}>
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
            margin: "0 auto 12px",
            border: "2px solid var(--border)",
            overflow: "hidden"
          }}>
            {profileAvatarUrl.trim() ? (
              <img src={profileAvatarUrl.trim()} alt={`${displayName} 프로필 사진`} style={{ width: "100%", height: "100%", objectFit: "cover" }} />
            ) : (
              userInitials
            )}
          </div>
          {profileAvatarUrl.trim() ? (
            <button
              type="button"
              onClick={() => {
                setProfileAvatarUrl("");
                setIsAvatarDeleted(true);
              }}
              style={{
                padding: "4px 10px",
                borderRadius: "8px",
                fontSize: "11px",
                color: "#dc2626",
                backgroundColor: "#fef2f2",
                border: "1px solid var(--border)",
                cursor: "pointer",
                margin: "0 auto 12px",
                display: "block",
                fontWeight: "bold"
              }}
            >
              사진 삭제
            </button>
          ) : null}
          <h2 style={{ fontSize: "18px", fontWeight: 800, color: "var(--fg)", marginBottom: "4px" }}>
            {displayName}
          </h2>
          <p style={{ fontSize: "13px", color: "var(--muted)", marginBottom: "16px" }}>
            {userEmail ?? "로그인 후 프로필을 저장할 수 있습니다."}
          </p>
          <div style={{ display: "flex", gap: "10px", justifyContent: "center" }}>
            <span className="badge" style={{ backgroundColor: "var(--bg)", border: "1px solid var(--border)", color: "var(--fg)" }}>
              총 {totalTrips}개의 여행
            </span>
            <span className="badge" style={{ backgroundColor: "var(--accent-subtle)", color: "var(--accent)" }}>
              {userEmail ? "여행자" : "미로그인"}
            </span>
          </div>

          <form 
            action={handleProfileSubmit} 
            style={{ marginTop: "18px", textAlign: "left", display: "grid", gap: "10px" }}
          >
            {/* Fallback avatar url for when file is not selected */}
            <input type="hidden" name="fallbackAvatarUrl" value={currentProfile?.avatarUrl || ""} />
            <input type="hidden" name="deleteAvatar" value={isAvatarDeleted ? "true" : "false"} />

            <div>
              <label style={{ fontSize: "11px", color: "var(--muted)", fontWeight: 800, display: "block", marginBottom: "4px" }}>
                표시 이름 (최대 2글자)
              </label>
              <input
                name="name"
                type="text"
                value={profileName}
                maxLength={2}
                onChange={(event) => setProfileName(event.target.value.slice(0, 2))}
                placeholder="동행들이 알아볼 이름"
                style={{ padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%", backgroundColor: "var(--bg)", fontSize: "13px" }}
              />
            </div>
            <div>
              <label style={{ fontSize: "11px", color: "var(--muted)", fontWeight: 800, display: "block", marginBottom: "4px" }}>
                프로필 사진 등록
              </label>
              <input
                name="avatarFile"
                type="file"
                accept="image/*"
                onChange={(event) => {
                  const file = event.target.files?.[0];
                  if (file) {
                    const previewUrl = URL.createObjectURL(file);
                    setProfileAvatarUrl(previewUrl);
                    setIsAvatarDeleted(false);
                  }
                }}
                style={{ padding: "12px", borderRadius: "12px", border: "1px solid var(--border)", width: "100%", backgroundColor: "var(--bg)", fontSize: "13px" }}
              />
            </div>
            <button
              type="submit"
              className="btn-primary"
              disabled={isProfileSaving || userEmail === null}
              style={{ width: "100%", padding: "12px", borderRadius: "12px", fontSize: "13px", fontWeight: 800, opacity: isProfileSaving || userEmail === null ? 0.7 : 1 }}
            >
              {isProfileSaving ? "저장 중..." : "프로필 저장"}
            </button>
            {profileMessage && (
              <p style={{ margin: 0, fontSize: "12px", color: profileMessage.includes("실패") ? "var(--danger)" : "var(--accent)", textAlign: "center" }}>
                {profileMessage}
              </p>
            )}
          </form>
        </div>

        {/* push notification toggle card */}
        <div className="card" style={{ padding: "16px 20px", borderRadius: "24px", marginBottom: "20px", border: "1px solid var(--border)", boxShadow: "var(--shadow-sm)", display: "flex", justifyContent: "space-between", alignItems: "center" }}>
          <div style={{ textAlign: "left" }}>
            <div style={{ fontSize: "14px", fontWeight: 700, color: "var(--fg)" }}>실시간 푸시 알림 받기</div>
            <div style={{ fontSize: "11px", color: "var(--muted)", marginTop: "2px", wordBreak: "keep-all" }}>
              {pushSupported ? "멤버 합류, 회비 요청 및 정산 독촉 알림 수신" : "이 브라우저는 알림을 지원하지 않습니다."}
            </div>
          </div>
          {pushSupported && (
            <button
              type="button"
              onClick={handlePushToggle}
              style={{
                border: "none",
                backgroundColor: pushEnabled ? "var(--secondary-subtle)" : "var(--border)",
                color: pushEnabled ? "var(--secondary)" : "var(--muted)",
                padding: "8px 14px",
                borderRadius: "10px",
                fontSize: "12px",
                fontWeight: "bold",
                cursor: "pointer",
                display: "flex",
                alignItems: "center",
                gap: "6px",
                transition: "all 0.2s ease"
              }}
            >
              <i className={pushEnabled ? "fa-solid fa-bell" : "fa-regular fa-bell-slash"}></i>
              {pushEnabled ? "활성화됨" : "비활성화"}
            </button>
          )}
        </div>

        {/* Unified Statistics Card: Cumulative spending */}
        <div className="card" style={{ padding: "20px", borderRadius: "24px", marginBottom: "20px", border: "1px solid var(--border)", boxShadow: "var(--shadow-sm)" }}>
          <div style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", marginBottom: "6px", textTransform: "uppercase" }}>여행 누적 총 지출</div>
          <h3 style={{ fontSize: "28px", fontWeight: 900, color: "var(--fg)", fontFamily: "var(--font-mono)" }}>
            ₩ {totalSpending.toLocaleString()}
          </h3>
          <p style={{ fontSize: "12px", color: "var(--muted)", marginTop: "4px" }}>등록된 모든 여행 경비의 합산(원화 환산 기준)</p>
        </div>

        {/* Spending Category Breakdown */}
        <div className="card" style={{ padding: "20px", borderRadius: "24px", marginBottom: "20px", border: "1px solid var(--border)", boxShadow: "var(--shadow-sm)" }}>
          <div style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", marginBottom: "16px", textTransform: "uppercase" }}>
            카테고리별 지출 통계
          </div>
          {totalSpending === 0 ? (
            <p style={{ fontSize: "13px", color: "var(--muted)", textAlign: "center", padding: "12px 0" }}>등록된 지출 내역이 없습니다.</p>
          ) : (
            <div style={{ display: "flex", flexDirection: "column", gap: "14px" }}>
              {categoriesList.map(({ category, amount, percentage }) => (
                <div key={category}>
                  <div style={{ display: "flex", justifyContent: "space-between", fontSize: "13px", marginBottom: "6px" }}>
                    <span style={{ fontWeight: 700, color: "var(--fg)" }}>{category}</span>
                    <span className="text-muted">
                      ₩ {amount.toLocaleString()} ({percentage}%)
                    </span>
                  </div>
                  <div style={{ height: "8px", borderRadius: "4px", backgroundColor: "var(--bg)", overflow: "hidden", border: "1px solid var(--border)" }}>
                    <div style={{
                      width: `${percentage}%`,
                      height: "100%",
                      backgroundColor: categoryColors[category] || "var(--muted)",
                      borderRadius: "4px"
                    }} />
                  </div>
                </div>
              ))}
            </div>
          )}
        </div>

        {/* Companions Breakdown */}
        <div className="card" style={{ padding: "20px", borderRadius: "24px", marginBottom: "24px", border: "1px solid var(--border)", boxShadow: "var(--shadow-sm)" }}>
          <div style={{ fontSize: "12px", fontWeight: 700, color: "var(--muted)", marginBottom: "16px", textTransform: "uppercase" }}>
            함께한 동행자 목록
          </div>
          {displayCompanions.length === 0 ? (
            <p style={{ fontSize: "13px", color: "var(--muted)", textAlign: "center", padding: "12px 0" }}>아직 등록된 다른 멤버가 없습니다.</p>
          ) : (
            <div style={{ display: "flex", flexDirection: "column", gap: "12px" }}>
              {displayCompanions.map((comp) => (
                <div key={comp.name} style={{ display: "flex", alignItems: "center", gap: "12px", padding: "10px 0", borderBottom: "1px dashed var(--border)" }}>
                  <div style={{ flex: 1 }}>
                    <span style={{ fontSize: "14px", fontWeight: 800, color: "var(--fg)", display: "block" }}>{comp.name}</span>
                    <span style={{ fontSize: "11px", color: "var(--muted)" }}>
                      함께한 여행: {comp.trips.join(", ")}
                    </span>
                  </div>
                  <span style={{ fontSize: "12px", fontWeight: 700, color: "var(--accent)", backgroundColor: "var(--accent-subtle)", padding: "4px 10px", borderRadius: "8px" }}>
                    {comp.count}회
                  </span>
                </div>
              ))}
            </div>
          )}
        </div>

        {/* Actions */}
        <div style={{ display: "flex", flexDirection: "column", gap: "10px" }}>
<button 
            className="btn-secondary"
            onClick={() => setIsLogoutConfirmOpen(true)}
            style={{
              width: "100%",
              padding: "14px",
              borderRadius: "14px",
              display: "flex",
              alignItems: "center",
              justifyContent: "center",
              gap: "8px",
              fontWeight: 700,
              fontSize: "14px",
              color: "#dc2626",
              border: "1px solid var(--border)"
            }}
          >
            <i className="fa-solid fa-right-from-bracket"></i> 로그아웃
          </button>
          <Link 
            href="/trips"
            prefetch={false}
            className="btn-primary"
            style={{
              width: "100%",
              padding: "14px",
              borderRadius: "14px",
              fontWeight: 800,
              fontSize: "14px",
              display: "flex",
              alignItems: "center",
              justifyContent: "center",
              textDecoration: "none"
            }}
          >
            메인 목록으로 돌아가기
          </Link>
          
          <button
            type="button"
            onClick={() => setIsWithdrawConfirmOpen(true)}
            disabled={isWithdrawing}
            style={{
              marginTop: "20px",
              fontSize: "12px",
              color: "var(--muted)",
              background: "none",
              border: "none",
              cursor: "pointer",
              textDecoration: "underline",
              textAlign: "center",
              width: "100%",
              fontWeight: "bold",
              opacity: isWithdrawing ? 0.6 : 1
            }}
          >
            {isWithdrawing ? "탈퇴 처리 중..." : "회원 탈퇴"}
          </button>
        </div>

      </div>

      {/* Logout CustomDialog */}
      <CustomDialog
        isOpen={isLogoutConfirmOpen}
        type="confirm"
        title="로그아웃"
        message="정말 로그아웃 하시겠습니까?"
        confirmLabel="로그아웃"
        cancelLabel="취소"
        onConfirm={handleLogout}
        onCancel={() => setIsLogoutConfirmOpen(false)}
      />

      {/* Withdrawal CustomDialog */}
      <CustomDialog
        isOpen={isWithdrawConfirmOpen}
        type="confirm"
        title="회원 탈퇴"
        message="정말 탈퇴하시겠습니까? 탈퇴 시 참여 중인 모든 여행 및 내가 등록한 데이터(일정, 경비, 사진 등)가 삭제되고 계정이 영구 삭제되며 복구할 수 없습니다."
        confirmLabel="탈퇴하기"
        cancelLabel="취소"
        onConfirm={handleWithdraw}
        onCancel={() => setIsWithdrawConfirmOpen(false)}
      />
    </div>
  );
}
