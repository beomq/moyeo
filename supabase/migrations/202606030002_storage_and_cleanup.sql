insert into storage.buckets (id, name, public) values ('trip-assets', 'trip-assets', false)
on conflict (id) do nothing;

create policy "trip_storage_member_read" on storage.objects for select using (
  bucket_id = 'trip-assets'
  and public.is_trip_member((storage.foldername(name))[2]::uuid)
);

create policy "trip_storage_editor_write" on storage.objects for insert with check (
  bucket_id = 'trip-assets'
  and (storage.foldername(name))[1] = 'trips'
  and public.trip_role((storage.foldername(name))[2]::uuid) in ('owner', 'editor')
);

create or replace function public.mark_expired_originals_deleted()
returns setof public.photos language sql security definer set search_path = public as $$
  update public.photos
  set original_url = null
  where original_url is not null and original_expires_at < now()
  returning *;
$$;
