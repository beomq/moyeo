import Link from "next/link";
import { notFound } from "next/navigation";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { acceptInviteAction } from "@/app/actions";

export const dynamic = "force-dynamic";

type InvitePageProps = {
  readonly params: Promise<{ readonly token: string }>;
};

type MockInvite = {
  trips: {
    id: string;
    title: string;
    start_date: string;
    end_date: string;
    description: string | null;
  } | null;
  profiles: {
    name: string | null;
  } | null;
  is_active: boolean;
  expires_at: string;
};

export default async function InvitePage({ params }: InvitePageProps) {
  const { token } = await params;
  const supabase = await createSupabaseServerClient();
  
  let invite: MockInvite | null = null;
  let isLoggedIn = false;
  let isAlreadyMember = false;

  if (supabase === null) {
    // Demo Mode fallback mockup
    invite = {
      trips: {
        id: "demo-trip",
        title: "가고시마 3박 4일 온천 여행 ♨️",
        start_date: "2026-07-25",
        end_date: "2026-07-28",
        description: "친구들과 함께 떠나는 가고시마 힐링 및 미식 일정"
      },
      profiles: {
        name: "재석 (데모)"
      },
      is_active: true,
      expires_at: new Date(Date.now() + 86400000).toISOString()
    };
  } else {
    // Fetch real invite details
    const { data: inviteData } = await supabase
      .from("trip_invites")
      .select("*, trips:trip_id(*), profiles:created_by(name)")
      .eq("token", token)
      .maybeSingle();
    
    if (inviteData) {
      invite = inviteData as any;
      
      const { data: userData } = await supabase.auth.getUser();
      isLoggedIn = userData?.user !== null;

      const inviteObj = inviteData as any;
      if (isLoggedIn && userData.user && inviteObj.trip_id) {
        const { data: memberCheck } = await supabase
          .from("trip_members")
          .select("id")
          .eq("trip_id", inviteObj.trip_id)
          .eq("user_id", userData.user.id)
          .eq("status", "accepted")
          .maybeSingle();
        if (memberCheck !== null) {
          isAlreadyMember = true;
        }
      }
    }
  }

  if (!invite || !invite.trips) {
    return (
      <div className="narrow-panel" style={{ textAlign: "center", padding: "80px 24px" }}>
        <i className="fa-solid fa-triangle-exclamation" style={{ fontSize: "48px", color: "var(--danger)", marginBottom: "20px" }}></i>
        <h1 style={{ fontSize: "22px", fontWeight: 900, marginBottom: "8px" }}>유효하지 않은 초대 링크</h1>
        <p style={{ color: "var(--muted)", fontSize: "14px", lineHeight: "1.6", marginBottom: "32px" }}>
          초대 링크가 만료되었거나 올바르지 않습니다.<br />여행 방장에게 새로운 초대 링크를 요청해 주세요.
        </p>
        <Link className="btn-primary" href="/trips" style={{ display: "inline-flex" }}>
          나의 여행 목록으로 가기
        </Link>
      </div>
    );
  }

  if (isAlreadyMember) {
    return (
      <div className="narrow-panel" style={{ padding: "60px 24px", display: "flex", flexDirection: "column", justifyContent: "center", minHeight: "90vh" }}>
        <div style={{
          background: "var(--surface)",
          border: "1px solid var(--border)",
          borderRadius: "28px",
          padding: "32px 24px",
          boxShadow: "var(--shadow-md)",
          textAlign: "center"
        }}>
          <div style={{
            width: "60px",
            height: "60px",
            borderRadius: "20px",
            backgroundColor: "var(--accent-subtle)",
            color: "var(--accent)",
            fontSize: "28px",
            display: "flex",
            alignItems: "center",
            justifyContent: "center",
            margin: "0 auto 20px"
          }}>
            <i className="fa-solid fa-circle-info"></i>
          </div>
          <h1 style={{ fontSize: "22px", fontWeight: 900, color: "var(--fg)", marginBottom: "12px" }}>
            이미 참여 중인 여행입니다!
          </h1>
          <p style={{ fontSize: "14px", color: "var(--muted)", lineHeight: 1.5, marginBottom: "24px" }}>
            귀하는 이미 이 여행 계획(<strong>{invite.trips.title}</strong>)의 구성원으로 등록되어 있습니다.
          </p>
          <Link 
            className="btn-primary" 
            href={`/trips/${invite.trips.id}`}
            style={{ width: "100%", height: "52px", borderRadius: "14px", fontSize: "15px", fontWeight: 800, display: "flex", alignItems: "center", justifyContent: "center", textDecoration: "none" }}
          >
            여행 대시보드로 이동
          </Link>
        </div>
      </div>
    );
  }

  // Format Dates
  const startDateStr = invite.trips.start_date.replace(/-/g, ". ");
  const endDateStr = invite.trips.end_date.replace(/-/g, ". ");
  const inviterName = invite.profiles?.name || "동행 방장";

  // description JSON 가공
  let tripDesc = invite.trips.description ?? "";
  try {
    if (tripDesc.startsWith("{") && tripDesc.endsWith("}")) {
      const parsed = JSON.parse(tripDesc);
      tripDesc = parsed.note || parsed.description || "";
    }
  } catch {
    // Ignore
  }

  return (
    <div className="narrow-panel" style={{ padding: "60px 24px", display: "flex", flexDirection: "column", justifyContent: "center", minHeight: "90vh" }}>
      {/* Visual Invite Card */}
      <div style={{
        background: "var(--surface)",
        border: "1px solid var(--border)",
        borderRadius: "28px",
        padding: "32px 24px",
        boxShadow: "var(--shadow-md)",
        textAlign: "center",
        position: "relative",
        overflow: "hidden"
      }}>
        {/* Confetti Decorative Icon */}
        <div style={{
          width: "60px",
          height: "60px",
          borderRadius: "20px",
          backgroundColor: "var(--accent-subtle)",
          color: "var(--accent)",
          fontSize: "28px",
          display: "flex",
          alignItems: "center",
          justifyContent: "center",
          margin: "0 auto 20px"
        }}>
          <i className="fa-solid fa-envelope-open-text"></i>
        </div>

        <p className="section-kicker" style={{ fontSize: "11px", fontWeight: 700, color: "var(--accent)", letterSpacing: "0.1em", textTransform: "uppercase", marginBottom: "6px" }}>
          Moyeo Invitation
        </p>
        
        <h1 style={{ fontSize: "22px", fontWeight: 900, color: "var(--fg)", marginBottom: "12px", lineHeight: 1.3 }}>
          여행 계획에 초대되었습니다! 🎉
        </h1>

        <p style={{ fontSize: "14px", color: "var(--muted)", lineHeight: 1.5, marginBottom: "24px" }}>
          <strong>{inviterName}</strong>님이 같이 즐기는 소중한 여행 일정관리에 귀하를 초대했습니다.
        </p>

        {/* Travel Info Brief */}
        <div className="card" style={{ padding: "20px", background: "var(--bg)", border: "1px solid var(--border)", borderRadius: "20px", textAlign: "left", marginBottom: "28px" }}>
          <div style={{ fontSize: "11px", fontWeight: 700, color: "var(--muted)", textTransform: "uppercase", marginBottom: "6px" }}>여행 제목</div>
          <div style={{ fontSize: "16px", fontWeight: 800, color: "var(--fg)", marginBottom: "14px" }}>{invite.trips.title}</div>
          
          <div style={{ display: "grid", gridTemplateColumns: "1fr 1fr", gap: "10px" }}>
            <div>
              <div style={{ fontSize: "10px", fontWeight: 700, color: "var(--muted)" }}>시작일</div>
              <div style={{ fontSize: "13px", fontWeight: 700, color: "var(--fg)" }}>{startDateStr}</div>
            </div>
            <div>
              <div style={{ fontSize: "10px", fontWeight: 700, color: "var(--muted)" }}>종료일</div>
              <div style={{ fontSize: "13px", fontWeight: 700, color: "var(--fg)" }}>{endDateStr}</div>
            </div>
          </div>

          {tripDesc && (
            <p style={{ fontSize: "12px", color: "var(--muted)", marginTop: "12px", borderTop: "1px dashed var(--border)", paddingTop: "10px", lineHeight: 1.4 }}>
              {tripDesc}
            </p>
          )}
        </div>

        {/* Action Flows based on Authentication state */}
        {!isLoggedIn && supabase !== null ? (
          <div>
            <div className="auth-status" style={{ marginBottom: "20px", backgroundColor: "oklch(95% 0.05 70)", color: "oklch(60% 0.18 70)", padding: "12px", borderRadius: "12px" }}>
              ⚠️ 여행 일정에 참여하려면 로그인이 필요합니다.
            </div>
            <Link 
              className="btn-primary" 
              href={`/login?next=/trips/invite/${token}`}
              style={{ width: "100%", height: "52px", borderRadius: "14px", fontSize: "15px", fontWeight: 800, display: "flex", alignItems: "center", justifyContent: "center" }}
            >
              <i className="fa-solid fa-right-to-bracket"></i> 로그인하고 참여하기
            </Link>
          </div>
        ) : (
          <form action={acceptInviteAction}>
            <input type="hidden" name="token" value={token} />
            <button 
              type="submit" 
              className="btn-primary" 
              style={{ width: "100%", height: "52px", borderRadius: "14px", fontSize: "15px", fontWeight: 800 }}
            >
              <i className="fa-solid fa-circle-check"></i> 여행 초대 수락하기
            </button>
          </form>
        )}
        
        <div style={{ marginTop: "16px" }}>
          <Link href="/trips" style={{ fontSize: "12px", color: "var(--muted)", fontWeight: 700, textDecoration: "underline" }}>
            거절하고 내 여행 목록으로 가기
          </Link>
        </div>
      </div>
    </div>
  );
}
