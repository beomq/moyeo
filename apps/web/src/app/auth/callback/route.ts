import { NextResponse } from "next/server";
import { createSupabaseServerClient } from "@/lib/supabase/server";

export async function GET(request: Request) {
  const { searchParams, origin } = new URL(request.url);
  const code = searchParams.get("code");
  const next = searchParams.get("next") ?? "/trips";

  if (code) {
    const supabase = await createSupabaseServerClient();
    if (supabase) {
      const { error } = await supabase.auth.exchangeCodeForSession(code);
      if (!error) {
        // Vercel 등 프록시 환경에서는 request.url의 origin이 내부 호스트로 잡혀
        // 세션 쿠키 도메인이 어긋날 수 있다. 공식 권장대로 프로덕션에선 x-forwarded-host를 사용한다.
        const forwardedHost = request.headers.get("x-forwarded-host");
        const isLocalEnv = process.env.NODE_ENV === "development";
        if (!isLocalEnv && forwardedHost) {
          return NextResponse.redirect(`https://${forwardedHost}${next}`);
        }
        return NextResponse.redirect(`${origin}${next}`);
      }
    }
  }

  // 로그인 실패 시 로그인 화면으로 리다이렉트
  return NextResponse.redirect(`${origin}/login?error=auth_callback_failed`);
}
