begin;

-- Profile pictures are for signed-in users. expense_storage_select grants that
-- already, so the policy that names no role is not needed.
drop policy if exists "avatar_storage_read" on storage.objects;

commit;
