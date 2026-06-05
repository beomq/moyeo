"use client";

import { useParams, notFound } from "next/navigation";
import { useState, useEffect } from "react";
import Link from "next/link";
import { useQueryClient } from "@tanstack/react-query";
import { useTripWorkspace, WORKSPACE_QUERY_KEY } from "@/lib/useTripWorkspace";
import { roleLabels } from "@/lib/constants";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";
import { TripNav } from "@/components/TripNav";

export default function SettingsPage() {
  const { tripId } = useParams<{ tripId: string }>();
  const { data: workspace } = useTripWorkspace(tripId);
  const queryClient = useQueryClient();

  const [currentUserId, setCurrentUserId] = useState<string | null>(null);

  useEffect(() => {
    const supabase = createSupabaseBrowserClient();
    if (supabase) {
      supabase.auth.getUser().then(({ data }) => {
        if (data?.user) {
          setCurrentUserId(data.user.id);
        }
      });
    }
  }, []);

  if (workspace === undefined) return null;
  if (workspace === null) notFound();

  const { trip, members } = workspace;

  const isOwner = currentUserId ? members.some((m) => m.id === currentUserId && m.role === "owner") : false;

  const handleUpdateRole = async (memberUserId: string, newRole: "editor" | "viewer") => {
    const supabase = createSupabaseBrowserClient();
    if (!supabase) return;

    const { error } = await supabase
      .from("trip_members")
      .update({ role: newRole })
      .eq("trip_id", trip.id)
      .eq("user_id", memberUserId);

    if (error) {
      alert("역할 변경 실패: " + error.message);
    } else {
      queryClient.invalidateQueries({ queryKey: WORKSPACE_QUERY_KEY(trip.id) });
    }
  };

  return (
    <div style={{ paddingBottom: "120px" }}>
      <header className="page-header glass" style={{ display: "flex", justifyContent: "space-between", alignItems: "center", padding: "16px 20px" }}>
        <Link href={`/trips/${trip.id}`} style={{ color: "var(--muted)", fontSize: "14px", fontWeight: 700, textDecoration: "none", display: "flex", alignItems: "center", gap: "6px" }}>
          <i className="fa-solid fa-chevron-left"></i> 대시보드
        </Link>
        <h2 style={{ fontSize: "18px", fontWeight: 800, margin: 0 }}>멤버 관리</h2>
        <div style={{ width: "60px" }}></div>
      </header>

      <div style={{ padding: "20px" }}>
        <section className="card" style={{ padding: "20px", borderRadius: "20px", border: "1px solid var(--border)", boxShadow: "var(--shadow-sm)", backgroundColor: "var(--surface)" }}>
          <h3 style={{ fontSize: "15px", fontWeight: 900, marginBottom: "12px", marginTop: 0 }}>멤버 권한 설정</h3>
          <p style={{ fontSize: "12px", color: "var(--muted)", marginBottom: "20px", lineHeight: "1.5" }}>
            여행장은 여행 멤버들의 권한을 변경할 수 있습니다.<br />
            * <b>메이트</b>: 일정, 장소, 경비, 사진의 추가/삭제/편집이 가능합니다.<br />
            * <b>게스트</b>: 조회만 가능하며 추가/삭제/다운로드가 불가능합니다.
          </p>

          <div style={{ display: "flex", flexDirection: "column", gap: "12px" }}>
            {members.map((member) => (
              <div 
                key={member.id} 
                style={{ 
                  display: "flex", 
                  justifyContent: "space-between", 
                  alignItems: "center", 
                  padding: "14px 16px", 
                  backgroundColor: "var(--bg)", 
                  borderRadius: "16px", 
                  border: "1px solid var(--border)" 
                }}
              >
                <div style={{ display: "flex", flexDirection: "column", gap: "2px" }}>
                  <span style={{ fontSize: "14px", fontWeight: 800 }}>{member.name}</span>
                  <small style={{ fontSize: "11px", color: "var(--muted)" }}>업로드 사진: {member.uploadCount}장</small>
                </div>
                
                {isOwner && member.id !== currentUserId && member.role !== "owner" ? (
                  <select
                    value={member.role}
                    onChange={(e) => handleUpdateRole(member.id, e.target.value as "editor" | "viewer")}
                    style={{ 
                      padding: "6px 12px", 
                      borderRadius: "8px", 
                      border: "1px solid var(--border)", 
                      fontSize: "12px", 
                      backgroundColor: "var(--surface)",
                      fontWeight: 700,
                      cursor: "pointer",
                      color: "var(--fg)"
                    }}
                  >
                    <option value="editor">메이트</option>
                    <option value="viewer">게스트</option>
                  </select>
                ) : (
                  <strong style={{ fontSize: "12px", fontWeight: 800, color: "var(--accent)" }}>
                    {roleLabels[member.role]}
                  </strong>
                )}
              </div>
            ))}
          </div>
        </section>
      </div>

      <TripNav tripId={trip.id} />
    </div>
  );
}
