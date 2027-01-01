begin;

-- A trip gains a member only when that person accepts an invite. An owner could
-- write any user id as an accepted member, or swap the id of an existing row,
-- and so pull in somebody who never agreed or who had left. Clients only ever
-- change a role; who the member is and whether they joined belongs to the RPCs.
drop policy if exists "members_insert_by_owner" on public.trip_members;
revoke insert, update on public.trip_members from public, anon, authenticated;
grant update (role) on public.trip_members to authenticated;

commit;
