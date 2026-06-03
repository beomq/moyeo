import { AuthPanel } from "@/components/AuthPanel";

export default function LoginPage() {
  return (
    <section className="narrow-panel">
      <p className="section-kicker">Supabase Auth</p>
      <h1>로그인</h1>
      <p>v1은 Google 로그인과 이메일 매직 링크를 사용합니다. 환경변수가 없으면 안전하게 데모 모드 안내를 표시합니다.</p>
      <AuthPanel />
    </section>
  );
}
