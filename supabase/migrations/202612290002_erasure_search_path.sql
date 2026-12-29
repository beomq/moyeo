begin;

-- Both functions qualify their private tables. Keep the same lookup path as
-- the other service-only erasure operations without replacing their bodies.
alter function public.drain_account_erasure_queues(uuid, uuid[])
  set search_path = pg_catalog, public;
alter function public.account_erasure_queue_residue(uuid, uuid[])
  set search_path = pg_catalog, public;

commit;
