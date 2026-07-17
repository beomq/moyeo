begin;

create or replace function public.reconcile_account_erasure_expenses(
  p_subject_id uuid
)
returns boolean
language plpgsql
security definer
set search_path = pg_catalog, public
as $$
begin
  if p_subject_id is null then
    raise exception 'subject_required';
  end if;

  update public.expenses expense
  set paid_by = expense.created_by,
      updated_at = now()
  where expense.paid_by = p_subject_id
    and expense.created_by <> p_subject_id;

  delete from public.expenses expense
  where expense.created_by = p_subject_id;

  return true;
end;
$$;

revoke all on function public.reconcile_account_erasure_expenses(uuid) from public, anon, authenticated;
grant execute on function public.reconcile_account_erasure_expenses(uuid) to service_role;

commit;
