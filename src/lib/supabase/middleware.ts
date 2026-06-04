import { createServerClient } from "@supabase/ssr";
import { NextResponse, type NextRequest } from "next/server";
import { readPublicSupabaseEnv } from "@/lib/env";

const publicUnauthenticatedPathPrefixes = ["/auth/callback"] as const;

export function isPublicUnauthenticatedPath(pathname: string): boolean {
  return pathname === "/login" || publicUnauthenticatedPathPrefixes.some((prefix) => pathname === prefix || pathname.startsWith(`${prefix}/`));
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
    return redirectToTrips(request);
  }

  return supabaseResponse;
}
