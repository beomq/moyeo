begin;

-- The RPC owners may see or change a share, its minor amount or its ledger row
-- when they may see its expense. Written as "id in (select every visible one)",
-- each statement first walked through all of them: changing one amount read
-- every expense of every person. Asked per row, the same questions are
-- answered by the primary keys. Who may see or change what is unchanged.
alter policy settlement_participants on public.expense_participants using (
    exists (select from public.expenses e where e.id = expense_participants.expense_id)
  );
alter policy profile_own_share on public.expense_participants using (
    user_id = (select private.settlement_actor())
    and exists (select from public.expenses e where e.id = expense_participants.expense_id)
  );
alter policy command_shares on public.expense_participants using (
    exists (select from public.expenses e where e.id = expense_participants.expense_id)
  );
alter policy command_share_lock on public.expense_participants using (
    exists (select from public.expenses e where e.id = expense_participants.expense_id)
  );
alter policy batch_guard_participant on public.expense_participants using (
    exists (select from public.expenses e where e.id = expense_participants.expense_id)
  );
alter policy editor_split_delete on public.expense_participants using (
    exists (select from public.expenses e where e.id = expense_participants.expense_id
    and e.visibility = 'trip' and public.trip_role(e.trip_id) in ('owner', 'editor'))
  );
alter policy editor_split_insert on public.expense_participants with check (
    exists (select from public.expenses e where e.id = expense_participants.expense_id
    and e.visibility = 'trip' and public.trip_role(e.trip_id) in ('owner', 'editor'))
  );
alter policy receipt_payer_share on public.expense_participants using (
    exists (select from public.expenses e where e.id = expense_participants.expense_id
    and e.visibility = 'trip' and e.paid_by = private.settlement_actor())
  );
alter policy settlement_minor on public.expense_participant_minor using (
    exists (select from public.expense_participants p where p.id = expense_participant_minor.expense_participant_id)
  );
alter policy profile_share_minor on public.expense_participant_minor using (
    exists (select from public.expense_participants p where p.id = expense_participant_minor.expense_participant_id)
  );
alter policy command_minor on public.expense_participant_minor using (
    exists (select from public.expense_participants p where p.id = expense_participant_minor.expense_participant_id)
  );
alter policy editor_minor on public.expense_participant_minor with check (
    exists (select from public.expense_participants p join public.expenses e on e.id = p.expense_id
    where p.id = expense_participant_minor.expense_participant_id
    and e.visibility = 'trip' and public.trip_role(e.trip_id) in ('owner', 'editor'))
  );
alter policy settlement_ledger on public.expense_currency_ledger using (
    exists (select from public.expenses e where e.id = expense_currency_ledger.expense_id)
  );
alter policy profile_ledger on public.expense_currency_ledger using (
    exists (select from public.expenses e where e.id = expense_currency_ledger.expense_id)
  );
alter policy command_ledger on public.expense_currency_ledger using (
    exists (select from public.expenses e where e.id = expense_currency_ledger.expense_id)
  );
alter policy editor_attach on public.expense_currency_ledger with check (
    exists (select from public.expenses e where e.id = expense_currency_ledger.expense_id
    and e.created_by = private.settlement_actor()
    and e.visibility = 'trip' and public.trip_role(e.trip_id) in ('owner', 'editor'))
  );
alter policy editor_amount on public.expense_currency_ledger using (
    exists (select from public.expenses e where e.id = expense_currency_ledger.expense_id
    and e.visibility = 'trip' and public.trip_role(e.trip_id) in ('owner', 'editor'))
  );
alter policy profile_displays on public.profiles using (
    exists (select from public.trip_members m where m.user_id = profiles.id and m.status = 'accepted')
  );

commit;
