"use client";

import type { Dispatch, SetStateAction } from "react";
import type { CurrentProfile } from "./myPageViewTypes";

type MyPageProfileCardProps = {
  readonly currentProfile: CurrentProfile | null;
  readonly displayName: string;
  readonly isAvatarDeleted: boolean;
  readonly isProfileSaving: boolean;
  readonly onProfileSubmit: (formData: FormData) => Promise<void>;
  readonly profileAvatarUrl: string;
  readonly profileMessage: string;
  readonly profileName: string;
  readonly setIsAvatarDeleted: Dispatch<SetStateAction<boolean>>;
  readonly setProfileAvatarUrl: Dispatch<SetStateAction<string>>;
  readonly setProfileName: Dispatch<SetStateAction<string>>;
  readonly totalTrips: number;
  readonly userEmail: string | null;
  readonly userInitials: string;
};

export function MyPageProfileCard({
  currentProfile,
  displayName,
  isAvatarDeleted,
  isProfileSaving,
  onProfileSubmit,
  profileAvatarUrl,
  profileMessage,
  profileName,
  setIsAvatarDeleted,
  setProfileAvatarUrl,
  setProfileName,
  totalTrips,
  userEmail,
  userInitials,
}: MyPageProfileCardProps) {
  return (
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
        action={onProfileSubmit}
        style={{ marginTop: "18px", textAlign: "left", display: "grid", gap: "10px" }}
      >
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
  );
}
