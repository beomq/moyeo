alter table public.profiles
  add column if not exists updated_at timestamptz;

update public.profiles
set updated_at = created_at
where updated_at is null;

alter table public.profiles
  alter column updated_at set default now();

do $$
begin
  if not exists (
    select 1
    from pg_policies
    where schemaname = 'public'
      and tablename = 'profiles'
      and policyname = 'profiles_update_self'
  ) then
    create policy "profiles_update_self"
      on public.profiles
      for update
      using (id = auth.uid())
      with check (id = auth.uid());
  end if;
end $$;
