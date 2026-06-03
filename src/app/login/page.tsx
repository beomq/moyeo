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
      <p>모여행은 편리하고 안전한 Google 소셜 로그인을 사용합니다. 환경변수가 미지정된 데모 환경에서는 데모 모드로 전환됩니다.</p>
      <AuthPanel />
    </section>
  );
}
