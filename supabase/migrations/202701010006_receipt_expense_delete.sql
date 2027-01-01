begin;

-- The guard also refused the foreign key's own ON DELETE SET NULL, so an
-- expense with a linked receipt could never be deleted. While the expense
-- exists, its receipt still cannot be unlinked or moved.
create or replace function private.guard_receipt_expense_update()
returns trigger
language plpgsql
security invoker
set search_path = pg_catalog, public
as $$
declare
  trusted_owner name;
begin
  -- Deleting an expense clears the link of its receipt through the foreign key.
  -- Only that action passes: it runs as the owner of the table, who sees
  -- every expense, and it changes nothing but the link.
  if old.expense_id is not null
    and new.expense_id is null
    and current_user::name = (
      select pg_catalog.pg_get_userbyid(receipts.relowner)
      from pg_catalog.pg_class receipts where receipts.oid = tg_relid
    )
    and to_jsonb(new) - 'expense_id' = to_jsonb(old) - 'expense_id'
    and not exists (select 1 from public.expenses expense where expense.id = old.expense_id)
  then
    return new;
  end if;

  select pg_catalog.pg_get_userbyid(function.proowner)
  into trusted_owner
  from pg_catalog.pg_proc function
  where function.oid =
    'private.link_expense_draft_receipt()'::pg_catalog.regprocedure;
  if current_user::name is distinct from trusted_owner
    or old.expense_id is not null
    or new.expense_id is null
    or new.trip_id is distinct from old.trip_id
    or new.created_by is distinct from old.created_by
    or not private.legacy_receipt_reference_safe(
      old.trip_id, old.id, old.image_url
    )
    or not exists (
      select 1
      from public.expenses expense
      where expense.id = new.expense_id
        and expense.receipt_id = old.id
        and expense.trip_id = old.trip_id
        and expense.created_by = old.created_by
    )
  then
    raise exception 'receipt_expense_link_immutable';
  end if;
  return new;
end;
$$;

commit;
