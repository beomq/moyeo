drop policy if exists "invites_manage_owner" on public.trip_invites;

create policy "invites_manage_owner_editor"
  on public.trip_invites
  for all
  using (public.trip_role(trip_id) in ('owner', 'editor'))
  with check (public.trip_role(trip_id) in ('owner', 'editor'));
