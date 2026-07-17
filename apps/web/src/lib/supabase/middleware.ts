import { createServerClient } from "@supabase/ssr";
import { NextResponse, type NextRequest } from "next/server";
import { readPublicSupabaseEnv } from "@/lib/env";

// 초대 링크(/trips/invite/...)는 비로그인 상태에서도 초대 카드를 보여줘야 하므로 공개 경로로 둔다.
const publicUnauthenticatedPathPrefixes = ["/auth/callback", "/trips/invite"] as const;
const receiptStreamPathPattern = /^\/api\/trips\/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}\/receipts\/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/iu;

export function isPublicUnauthenticatedPath(pathname: string): boolean {
  return pathname === "/login" || receiptStreamPathPattern.test(pathname) || publicUnauthenticatedPathPrefixes.some((prefix) => pathname === prefix || pathname.startsWith(`${prefix}/`));
}

function redirectToLogin(request: NextRequest): NextResponse {
  const redirectUrl = request.nextUrl.clone();
  redirectUrl.pathname = "/login";
  redirectUrl.search = "";
  const nextPath = `${request.nextUrl.pathname}${request.nextUrl.search}`;
  if (nextPath !== "/") {
    redirectUrl.searchParams.set("next", nextPath);
  }
  return NextResponse.redirect(redirectUrl);
}

function redirectToTrips(request: NextRequest): NextResponse {
  const redirectUrl = request.nextUrl.clone();
  redirectUrl.pathname = "/trips";
  redirectUrl.search = "";
  return NextResponse.redirect(redirectUrl);
}

export async function updateSession(request: NextRequest) {
  let supabaseResponse = NextResponse.next({
    request,
  });

  const env = readPublicSupabaseEnv();
  if (env === null) {
    return isPublicUnauthenticatedPath(request.nextUrl.pathname) ? supabaseResponse : redirectToLogin(request);
  }

  const supabase = createServerClient(env.url, env.anonKey, {
    cookies: {
      getAll() {
        return request.cookies.getAll();
      },
      setAll(cookiesToSet) {
        cookiesToSet.forEach(({ name, value }) => request.cookies.set(name, value));
        supabaseResponse = NextResponse.next({
          request,
        });
        cookiesToSet.forEach(({ name, value, options }) =>
          supabaseResponse.cookies.set(name, value, options)
        );
      },
    },
  });

  // 중요: 사용자 세션 정보를 로드하면서 만료 임박한 세션 쿠키를 갱신합니다.
  const { data } = await supabase.auth.getUser();
  const isLoggedIn = data.user !== null;
  const isPublicPath = isPublicUnauthenticatedPath(request.nextUrl.pathname);

  if (!isLoggedIn && !isPublicPath) {
    return redirectToLogin(request);
  }

  if (isLoggedIn && request.nextUrl.pathname === "/login") {
    // 로그인 후 돌아갈 경로(next)가 앱 내부 경로면 그쪽으로, 아니면 여행 목록으로 보낸다.
    const nextPath = request.nextUrl.searchParams.get("next");
    if (nextPath && nextPath.startsWith("/") && !nextPath.startsWith("//")) {
      const redirectUrl = request.nextUrl.clone();
      redirectUrl.pathname = nextPath.split("?")[0] ?? "/trips";
      redirectUrl.search = nextPath.includes("?") ? `?${nextPath.split("?").slice(1).join("?")}` : "";
      return NextResponse.redirect(redirectUrl);
    }
    return redirectToTrips(request);
  }

  return supabaseResponse;
}
