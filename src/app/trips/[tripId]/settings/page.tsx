"use client";

import { useParams, notFound } from "next/navigation";
import { useState, useEffect } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { useTripWorkspace, WORKSPACE_QUERY_KEY } from "@/lib/useTripWorkspace";
import { createInviteAction } from "@/app/actions";
import { TripHeader } from "@/components/TripHeader";
import { roleLabels } from "@/lib/constants";
import { createSupabaseBrowserClient } from "@/lib/supabase/browser";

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
    <section className="page-shell">
      <TripHeader trip={trip} />
      <div className="split-layout">
        <section className="narrow-card">
          <p className="section-kicker">Invite policy</p>
          <h2>초대 링크 생성</h2>
          <p>만료일, 최대 사용 횟수, 즉시 비활성화를 Edge Function/RPC에서 원자적으로 처리합니다.</p>
          <form className="stacked-form" action={createInviteAction}>
            <input name="tripId" type="hidden" value={trip.id} />
            <label>
              이메일 제한(선택)
              <input name="email" type="email" placeholder="friend@example.com" />
            </label>
            <div className="form-row">
              <label>
                만료(일)
                <input name="expiresInDays" type="number" min="1" max="30" defaultValue="7" required />
              </label>
              <label>
                최대 사용
                <input name="maxUses" type="number" min="1" max="100" defaultValue="10" required />
              </label>
            </div>
            <label style={{ display: "block", marginTop: "10px" }}>
              부여할 권한
              <select 
                name="role" 
                defaultValue="editor"
                style={{ 
                  width: "100%", 
                  padding: "10px", 
                  borderRadius: "10px", 
                  border: "1px solid var(--border)", 
                  backgroundColor: "var(--surface)", 
                  marginTop: "6px",
                  fontSize: "13px"
                }}
              >
                <option value="editor">에디터 (편집 가능)</option>
                <option value="viewer">뷰어 (조회만 가능)</option>
              </select>
            </label>
            <button className="button button--dark" type="submit" style={{ marginTop: "14px" }}>초대 링크 생성</button>
          </form>
        </section>
        <section className="member-list">
          <h2>멤버 권한 설정</h2>
          <div style={{ display: "flex", flexDirection: "column", gap: "12px", marginTop: "16px" }}>
            {members.map((member) => (
              <div 
                key={member.id} 
                style={{ 
                  display: "flex", 
                  justifyContent: "space-between", 
                  alignItems: "center", 
                  padding: "12px 16px", 
                  background: "var(--surface)", 
                  borderRadius: "12px", 
                  border: "1px solid var(--border)" 
                }}
              >
                <div style={{ display: "flex", flexDirection: "column", gap: "2px" }}>
                  <span style={{ fontSize: "14px", fontWeight: 800 }}>{member.name}</span>
                  <small style={{ fontSize: "11px", color: "var(--muted)" }}>{member.uploadCount} uploads</small>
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
                      cursor: "pointer"
                    }}
                  >
                    <option value="editor">에디터</option>
                    <option value="viewer">뷰어</option>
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
    </section>
  );
}
