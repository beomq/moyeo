-- A visibility change bumps both the shared and the viewer revision of a trip.
-- Bumping them in old-to-new order made opposite changes in one trip deadlock,
-- so the shared revision is now always locked first.
create or replace function private.invalidate_settlement_read()
returns trigger language plpgsql security definer set search_path = pg_catalog as $$
declare
  source_ids uuid[];
  parent record;
begin
  case tg_table_name
    when 'trips' then perform private.bump_settlement_revision(new.id);
    when 'trip_members','expense_currency_drafts' then
      if tg_op='UPDATE' and old.trip_id<>new.trip_id then
        perform private.bump_settlement_revision(old.trip_id);
      end if;
      perform private.bump_settlement_revision(coalesce(new.trip_id,old.trip_id));
    when 'expenses' then
      if tg_op='UPDATE' and old.visibility<>new.visibility then
        if new.visibility='private' then
          perform private.bump_settlement_revision(old.trip_id);
          perform private.bump_settlement_revision(new.trip_id,new.created_by);
        else
          perform private.bump_settlement_revision(new.trip_id);
          perform private.bump_settlement_revision(old.trip_id,old.created_by);
        end if;
      elsif tg_op='DELETE' then
        perform private.bump_settlement_revision(old.trip_id,case when old.visibility='private' then old.created_by end);
      else
        perform private.bump_settlement_revision(new.trip_id,case when new.visibility='private' then new.created_by end);
      end if;
    when 'expense_participant_minor' then
      select array_agg(p.expense_id) into source_ids from public.expense_participants p
      where p.id in (old.expense_participant_id,new.expense_participant_id);
    when 'expense_participants','expense_currency_ledger' then
      source_ids := array[old.expense_id,new.expense_id];
  end case;
  -- If the parent already disappeared, its own trigger covers the deletion.
  if source_ids is not null then
    for parent in select trip_id,visibility,created_by from public.expenses
      where id=any(source_ids) order by trip_id,id
    loop
      perform private.bump_settlement_revision(parent.trip_id,
        case when parent.visibility='private' then parent.created_by end);
    end loop;
  end if;
  return null;
end $$;
