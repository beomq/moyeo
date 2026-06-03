import Link from "next/link";
import { redirect } from "next/navigation";
import { createSupabaseServerClient } from "@/lib/supabase/server";

export default async function HomePage() {
  const supabase = await createSupabaseServerClient();
  if (supabase !== null) {
    const { data } = await supabase.auth.getUser();
    if (data?.user !== null) {
      redirect("/trips");
    }
  }
  return (
    <div className="login-container" style={{ justifyContent: "center", minHeight: "90vh" }}>
      <div className="brand-section">
        <div className="brand-logo" style={{ animation: "pulse 2s infinite" }}>
          <i className="fa-solid fa-plane-departure"></i>
        </div>
        <h1 style={{ fontSize: "32px", fontWeight: 800 }}>모여행 (moyeo)</h1>
        <p style={{ marginTop: "8px", fontSize: "16px", color: "var(--muted)" }}>
          함께 떠나는 설렘, 기록의 즐거움
        </p>
      </div>

      <div style={{ display: "flex", flexDirection: "column", gap: "16px", marginTop: "40px", padding: "0 12px" }}>
        <p className="text-center text-sm text-muted" style={{ lineHeight: 1.6 }}>
          일정, 장소, 경비, 사진을 초대된 멤버와 실시간으로 공유하고 함께 작성하는 여행 오퍼레이팅 시스템
        </p>
        
        <Link href="/login" className="btn-primary" style={{ textDecoration: "none" }}>
          <i className="fa-solid fa-right-to-bracket"></i> 시작하기 (로그인)
        </Link>

        <Link href="/trips" className="btn-secondary text-center" style={{ textDecoration: "none", fontWeight: 700 }}>
          <i className="fa-solid fa-compass"></i> 데모 여행 둘러보기
        </Link>
      </div>
      
      <div className="text-center" style={{ marginTop: "48px" }}>
        <span className="badge">v1.0.0 Stable</span>
      </div>
    </div>
  );
}

