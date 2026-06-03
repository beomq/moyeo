import type { SupabaseClient } from "@supabase/supabase-js";
import type { Database } from "./database";

type ServerClient = SupabaseClient<Database>;

export const AVATAR_BUCKET = "trip-assets";
const PUBLIC_MARKER = "/trip-assets/";
const SIGNED_TTL_SECONDS = 60 * 60;

/**
 * profiles.avatar_url 에 저장된 값을 storage object path 로 정규화한다.
 * - storage path("avatars/{uid}/{file}") → 그대로 반환
 * - legacy public URL(".../trip-assets/avatars/...") → path 부분만 추출
 * - 외부(http) URL 또는 빈 값 → null
 */
export function normalizeAvatarPath(stored: string | null | undefined): string | null {
  if (!stored) {
    return null;
  }
  const markerIndex = stored.indexOf(PUBLIC_MARKER);
  if (markerIndex !== -1) {
    const path = stored.slice(markerIndex + PUBLIC_MARKER.length).split("?")[0] || "";
    return path.length > 0 ? path : null;
  }
  if (stored.startsWith("http")) {
    return null;
  }
  return stored;
}

/** 단일 아바타 저장값을 표시용 signed URL 로 변환한다. */
export async function signAvatarUrl(supabase: ServerClient, stored: string | null | undefined): Promise<string | null> {
  const path = normalizeAvatarPath(stored);
  if (path === null) {
    return null;
  }
  const { data } = await supabase.storage.from(AVATAR_BUCKET).createSignedUrl(path, SIGNED_TTL_SECONDS);
  return data?.signedUrl ?? null;
}

/** 여러 아바타 저장값을 한 번에 서명한다. 반환 맵의 키는 정규화된 storage path. */
export async function signAvatarUrlMap(
  supabase: ServerClient,
  storedValues: readonly (string | null | undefined)[]
): Promise<ReadonlyMap<string, string>> {
  const paths = [...new Set(storedValues.map(normalizeAvatarPath).filter((p): p is string => p !== null))];
  if (paths.length === 0) {
    return new Map<string, string>();
  }
  const { data } = await supabase.storage.from(AVATAR_BUCKET).createSignedUrls(paths, SIGNED_TTL_SECONDS);
  const map = new Map<string, string>();
  (data ?? []).forEach((item) => {
    if (item.path !== null && item.signedUrl !== null) {
      map.set(item.path, item.signedUrl);
    }
  });
  return map;
}
