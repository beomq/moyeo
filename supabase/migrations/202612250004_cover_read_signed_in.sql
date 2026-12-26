begin;

-- covers/ is for signed-in users; covers/<trip id>/ for that trip's members.
drop policy if exists "trip_storage_cover_read" on storage.objects;

create policy "trip_storage_cover_read"
  on storage.objects
  for select to authenticated
  using (
    bucket_id = 'trip-assets'
    and (storage.foldername(name))[1] = 'covers'
    and (
      private.try_uuid((storage.foldername(name))[2]) is null
      or public.is_trip_member(private.try_uuid((storage.foldername(name))[2]))
    )
  );

commit;
