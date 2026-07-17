"use client";

import { useEffect, useState } from "react";
import Link from "next/link";
import { useRouter } from "next/navigation";
import { updateProfileAction } from "@/app/actions";
import { withdrawUserAction } from "@/app/deleteActions";
import { CustomDialog } from "@/components/CustomDialog";
import {
  getPushSubscriptionState,
  subscribeUserToPush,
  unsubscribeUserFromPush,
} from "@/lib/push";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";
import { useViewerLogout } from "@/providers/QueryProvider";
import { MyPageProfileCard } from "./MyPageProfileCard";
import { MyPageSummaryCards } from "./MyPageSummaryCards";
import type { CompanionInfo, CurrentProfile } from "./myPageViewTypes";

type MyPageClientProps = {
  readonly totalTrips: number;
  readonly totalSpending: number;
  readonly categorySpending: Record<string, number>;
  readonly companions: readonly CompanionInfo[];
  readonly currentProfile: CurrentProfile | null;
};

export function MyPageClient({
  totalTrips,
  totalSpending,
  categorySpending,
  companions,
  currentProfile,
}: MyPageClientProps) {
  const router = useRouter();
  const logout = useViewerLogout();
  const [userEmail, setUserEmail] = useState<string | null>(currentProfile?.email ?? null);
  const [profileName, setProfileName] = useState(currentProfile?.name ?? "");
  const [profileAvatarUrl, setProfileAvatarUrl] = useState(currentProfile?.avatarUrl ?? "");
  const [isAvatarDeleted, setIsAvatarDeleted] = useState(false);
  const [profileMessage, setProfileMessage] = useState("");
  const [isProfileSaving, setIsProfileSaving] = useState(false);
  const [isLogoutConfirmOpen, setIsLogoutConfirmOpen] = useState(false);
  const [isWithdrawConfirmOpen, setIsWithdrawConfirmOpen] = useState(false);
  const [isWithdrawing, setIsWithdrawing] = useState(false);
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
    void checkPushState();
  }, []);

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
    void fetchUser();
  }, [userEmail]);

  async function handleWithdraw() {
    setIsWithdrawConfirmOpen(false);
    setIsWithdrawing(true);
    try {
      const result = await withdrawUserAction();
      if (result.success) {
        window.location.href = "/login";
        return;
      }
      console.error("탈퇴 실패:", result.error);
      alert(`탈퇴 처리에 실패했습니다:\n${result.error || "알 수 없는 오류"}`);
      setIsWithdrawing(false);
    } catch (error) {
      const message = error instanceof Error ? error.message : "네트워크 오류";
      console.error("탈퇴 예외 발생:", error);
      alert(`탈퇴 처리 중 오류가 발생했습니다:\n${message}`);
      setIsWithdrawing(false);
    }
  }

  async function handlePushToggle() {
    if (pushEnabled) {
      const success = await unsubscribeUserFromPush();
      if (success) {
        setPushEnabled(false);
        return;
      }
      alert("알림 구독 해제에 실패했습니다.");
      return;
    }
    const success = await subscribeUserToPush();
    if (success) {
      setPushEnabled(true);
      return;
    }
    alert("알림 구독에 실패했습니다. (알림 권한 허용이 필요합니다)");
  }

  async function handleLogout() {
    setIsLogoutConfirmOpen(false);
    await logout();
  }

  async function handleProfileSubmit(formData: FormData) {
    setIsProfileSaving(true);
    setProfileMessage("");
    try {
      await updateProfileAction(formData);
      setProfileMessage("프로필이 저장되었습니다.");
      router.refresh();
    } catch (error) {
      const message = error instanceof Error ? error.message : "알 수 없는 에러가 발생했습니다.";
      console.error("프로필 저장 실패:", error);
      setProfileMessage(`프로필 저장에 실패했습니다: ${message}`);
    } finally {
      setIsProfileSaving(false);
    }
  }

  const categories = Object.entries(categorySpending)
    .map(([category, amount]) => ({
      category,
      amount,
      percentage: totalSpending > 0 ? Math.round((amount / totalSpending) * 100) : 0,
    }))
    .sort((left, right) => right.amount - left.amount);
  const displayName = profileName.trim() || userEmail?.split("@")[0] || "여행자";
  const userInitials = displayName.slice(0, 2).toUpperCase();
  const displayCompanions = companions.filter(
    (companion) =>
      companion.name !== userEmail &&
      companion.name !== displayName &&
      companion.name !== "여행자",
  );
  const categoryColors: Readonly<Record<string, string>> = {
    식비: "#ef4444",
    쇼핑: "#10b981",
    교통: "#3b82f6",
    숙박: "#ec4899",
    기타: "var(--muted)",
  };

  return (
    <div style={{ paddingBottom: "60px", minHeight: "100vh", backgroundColor: "var(--bg)" }}>
      <header className="page-header glass" style={{ display: "flex", alignItems: "center", padding: "16px 20px" }}>
        <Link href="/trips" prefetch={false} style={{ color: "var(--fg)", fontSize: "16px", textDecoration: "none" }} aria-label="나의 여행들로 돌아가기">
          <i className="fa-solid fa-chevron-left" style={{ marginRight: "8px" }}></i>
        </Link>
        <h2 style={{ fontSize: "18px", fontWeight: 800, margin: 0 }}>마이페이지</h2>
      </header>
      <div style={{ padding: "20px", maxWidth: "480px", margin: "0 auto" }}>
        <MyPageProfileCard
          currentProfile={currentProfile}
          displayName={displayName}
          isAvatarDeleted={isAvatarDeleted}
          isProfileSaving={isProfileSaving}
          onProfileSubmit={handleProfileSubmit}
          profileAvatarUrl={profileAvatarUrl}
          profileMessage={profileMessage}
          profileName={profileName}
          setIsAvatarDeleted={setIsAvatarDeleted}
          setProfileAvatarUrl={setProfileAvatarUrl}
          setProfileName={setProfileName}
          totalTrips={totalTrips}
          userEmail={userEmail}
          userInitials={userInitials}
        />
        <MyPageSummaryCards
          categories={categories}
          categoryColors={categoryColors}
          companions={displayCompanions}
          isWithdrawing={isWithdrawing}
          onLogoutClick={() => setIsLogoutConfirmOpen(true)}
          onPushToggle={handlePushToggle}
          onWithdrawClick={() => setIsWithdrawConfirmOpen(true)}
          pushEnabled={pushEnabled}
          pushSupported={pushSupported}
          totalSpending={totalSpending}
        />
      </div>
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
