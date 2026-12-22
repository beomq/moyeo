begin;

-- Only the buyer's link proves this was a purchase with an explicit rate.
-- Do not infer provenance from legacy expenses.fx_rate (often a placeholder).
grant select (expense_id) on private.shopping_costs to settlement_reader_20261221;
create policy settlement_own_purchase on private.shopping_costs
  for select to settlement_reader_20261221
  using (buyer = (select private.settlement_actor()));

alter function private.settlement_rows(uuid,uuid[]) rename to settlement_rows_with_batches;
create function private.settlement_rows(p_trip_id uuid,p_ids uuid[])
returns table(expense_date date,id uuid,payload jsonb)
language sql stable security invoker set search_path=pg_catalog as $$
  select r.expense_date, r.id,
    case when r.payload->>'visibility' = 'private'
      and r.payload->>'created_by' = (select private.settlement_actor())::text
      and exists (select from private.shopping_costs c where c.expense_id = r.id)
    then r.payload || jsonb_build_object('private_purchase', jsonb_build_object(
      'total_amount', trim_scale((r.payload->>'total_amount')::numeric)::text,
      'fx_rate', trim_scale((r.payload->>'fx_rate')::numeric)::text))
    else r.payload end
  from private.settlement_rows_with_batches(p_trip_id,p_ids) r
$$;
revoke all on function private.settlement_rows(uuid,uuid[]) from public,anon,authenticated,service_role;
grant execute on function private.settlement_rows(uuid,uuid[]) to settlement_reader_20261221;

commit;
