begin;

-- Production lacks two things these files have always had: this index of
-- 202606050002 and the default of 202606030005. Where both exist, nothing
-- changes. Rows are left as they are.
create index if not exists schedule_votes_trip_id_idx on public.schedule_votes (trip_id);
alter table public.profiles alter column updated_at set default now();

commit;
