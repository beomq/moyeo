-- Allow trip owner to remove other members (kick).
-- Existing members_delete_self only allows user_id = auth.uid().

begin;

drop policy if exists "members_delete_by_owner" on public.trip_members;

create policy "members_delete_by_owner"
  on public.trip_members
  for delete
  to authenticated
  using (
    exists (
      select 1
      from public.trip_members owner_row
      where owner_row.trip_id = trip_members.trip_id
        and owner_row.user_id = auth.uid()
        and owner_row.role = 'owner'
        and owner_row.status = 'accepted'
    )
    and user_id != auth.uid()
  );

commit;
