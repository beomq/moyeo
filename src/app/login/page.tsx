import { redirect } from "next/navigation";
import { createSupabaseServerClient } from "@/lib/supabase/server";
import { AuthPanel } from "@/components/AuthPanel";

export default async function LoginPage() {
  const supabase = await createSupabaseServerClient();
  if (supabase !== null) {
    const { data } = await supabase.auth.getUser();
    if (data?.user !== null) {
      redirect("/trips");
    }
  }
  return (
    <section className="narrow-panel">
      <p className="section-kicker">Supabase Auth</p>
      <h1>로그인</h1>
      <p>v1은 Google 로그인과 이메일 매직 링크를 사용합니다. 환경변수가 없으면 안전하게 데모 모드 안내를 표시합니다.</p>
      <AuthPanel />
    </section>
  );
}
