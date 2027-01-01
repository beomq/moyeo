begin;

-- Supabase grants new functions to anon and authenticated by name, and this
-- one never took that back: anybody could read and clear expired originals of
-- every trip. Only the cleanup-originals worker calls it, as service_role.
revoke all on function public.mark_expired_originals_deleted()
  from public, anon, authenticated;
grant execute on function public.mark_expired_originals_deleted()
  to service_role;

commit;
