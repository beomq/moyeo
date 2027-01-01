begin;

-- Parse the expected predicates against empty tables of the same shape. This
-- pins even subqueries and WITH CHECK without depending on how a particular
-- PostgreSQL release prints casts or line breaks. Never change live policies.
create schema expected_access;
create table expected_access.profiles (like public.profiles);
create table expected_access.trips (like public.trips);
create table expected_access.expenses (like public.expenses);
create table expected_access.expense_participants (like public.expense_participants);
create table expected_access.expense_items (like public.expense_items);
create table expected_access.expense_item_members (like public.expense_item_members);
create table expected_access.receipts (like public.receipts);

-- Direct client policies.
create policy "profiles_insert_self" on expected_access.profiles for insert
  with check (id = auth.uid());
create policy "profiles_read_self" on expected_access.profiles for select to authenticated
  using (id = auth.uid());
create policy "profiles_update_self" on expected_access.profiles for update
  using (id = auth.uid())
  with check (id = auth.uid());
create policy "trips_delete_owner" on expected_access.trips for delete
  using (public.trip_role(id) = 'owner');
create policy "trips_read_members" on expected_access.trips for select to authenticated
  using (public.is_trip_member(id));
create policy "trips_update_owner" on expected_access.trips for update
  using (public.trip_role(id) = 'owner');
create policy "expenses_delete_canonical" on expected_access.expenses for delete to authenticated
  using ( public.is_trip_member(trip_id) and public.trip_role(trip_id) in ('owner', 'editor') and created_by = auth.uid() );
create policy "expenses_insert_canonical" on expected_access.expenses for insert to authenticated
  with check ( public.is_trip_member(trip_id) and public.trip_role(trip_id) in ('owner', 'editor') and created_by = auth.uid() );
create policy "expenses_select_canonical" on expected_access.expenses for select to authenticated
  using ( public.is_trip_member(trip_id) and (visibility = 'trip' or created_by = auth.uid()) );
create policy "expenses_update_canonical" on expected_access.expenses for update to authenticated
  using ( public.is_trip_member(trip_id) and public.trip_role(trip_id) in ('owner', 'editor') and created_by = auth.uid() )
  with check ( public.is_trip_member(trip_id) and public.trip_role(trip_id) in ('owner', 'editor') and created_by = auth.uid() );
create policy "expense_participants_delete_canonical" on expected_access.expense_participants for delete to authenticated
  using (private.expense_write_access(expense_id));
create policy "expense_participants_insert_canonical" on expected_access.expense_participants for insert to authenticated
  with check (private.expense_write_access(expense_id));
create policy "expense_participants_select_canonical" on expected_access.expense_participants for select to authenticated
  using (private.expense_read_access(expense_id));
create policy "expense_participants_update_canonical" on expected_access.expense_participants for update to authenticated
  using (private.expense_write_access(expense_id))
  with check (private.expense_write_access(expense_id));
create policy "expense_items_delete_canonical" on expected_access.expense_items for delete to authenticated
  using (private.expense_write_access(expense_id));
create policy "expense_items_insert_canonical" on expected_access.expense_items for insert to authenticated
  with check (private.expense_write_access(expense_id));
create policy "expense_items_select_canonical" on expected_access.expense_items for select to authenticated
  using (private.expense_read_access(expense_id));
create policy "expense_items_update_canonical" on expected_access.expense_items for update to authenticated
  using (private.expense_write_access(expense_id))
  with check (private.expense_write_access(expense_id));
create policy "expense_item_members_delete_canonical" on expected_access.expense_item_members for delete to authenticated
  using ( private.expense_write_access((select expense_id from public.expense_items where id = expense_item_id)) );
create policy "expense_item_members_insert_canonical" on expected_access.expense_item_members for insert to authenticated
  with check ( private.expense_write_access((select expense_id from public.expense_items where id = expense_item_id)) );
create policy "expense_item_members_select_canonical" on expected_access.expense_item_members for select to authenticated
  using ( private.expense_read_access((select expense_id from public.expense_items where id = expense_item_id)) );
create policy "expense_item_members_update_canonical" on expected_access.expense_item_members for update to authenticated
  using ( private.expense_write_access((select expense_id from public.expense_items where id = expense_item_id)) )
  with check ( private.expense_write_access((select expense_id from public.expense_items where id = expense_item_id)) );
create policy "receipts_delete_canonical" on expected_access.receipts for delete to authenticated
  using (private.receipt_write_access(id));
create policy "receipts_insert_canonical" on expected_access.receipts for insert to authenticated
  with check (private.receipt_insert_access(trip_id, expense_id, created_by));
create policy "receipts_select_canonical" on expected_access.receipts for select to authenticated
  using (private.receipt_read_access(id));
create policy "receipts_update_canonical" on expected_access.receipts for update to authenticated
  using (private.receipt_write_access(id))
  with check (private.receipt_write_access(id));

-- Internal RPC owners only.
create policy profile_displays on expected_access.profiles for select to profile_reader_20261221
  using (exists (select from public.trip_members m where m.user_id = profiles.id and m.status = 'accepted'));
create policy claim_lock_only on expected_access.trips as restrictive for update to trip_claim_20261221
  using (public.trip_role(id)='owner')
  with check(false);
create policy claim_lock_trip on expected_access.trips for update to trip_claim_20261221
  using (public.trip_role(id)='owner')
  with check(false);
create policy claim_owner_trip on expected_access.trips for select to trip_claim_20261221
  using (public.trip_role(id)='owner');
create policy command_trip on expected_access.trips for select to settlement_command_20261221
  using (public.is_trip_member(id));
create policy command_trip_lock on expected_access.trips for update to settlement_command_20261221
  using (public.is_trip_member(id))
  with check(false);
create policy command_trip_read on expected_access.trips for select to receipt_writer_20261221,expense_editor_20261221
  using (public.is_trip_member(id));
create policy command_trip_readonly on expected_access.trips as restrictive for update to settlement_command_20261221
  using (true)
  with check(false);
create policy metadata_owner_read on expected_access.trips for select to trip_metadata_writer_20261221
  using (public.trip_role(id) = 'owner');
create policy profile_trips on expected_access.trips for select to profile_reader_20261221
  using (public.is_trip_member(id));
create policy schedule_move_trip_lock on expected_access.trips for update to schedule_mover_20261221
  using (public.can_manage_trip_itinerary(id))
  with check (false);
create policy schedule_move_trip_read on expected_access.trips for select to schedule_mover_20261221
  using (public.can_manage_trip_itinerary(id));
create policy schedule_move_trip_readonly on expected_access.trips as restrictive for update to schedule_mover_20261221
  using (true)
  with check (false);
create policy settlement_trip_read on expected_access.trips for select to settlement_reader_20261221
  using (public.is_trip_member(id));
create policy shopping_trip on expected_access.trips for select to shopping_writer_20261221
  using (public.is_trip_member(id));
create policy batch_guard_parent on expected_access.expenses for select to batch_guard_20261221
  using (id in (select expense_id from private.settlement_expense_locks where batch_id is not null));
create policy batch_parent_close on expected_access.expenses for update to batch_writer_20261221
  using (visibility='trip' and public.is_trip_member(trip_id) and exists ( select from private.settlement_expense_locks l join private.settlement_batches b on b.id=l.batch_id where l.expense_id=expenses.id and b.trip_id=expenses.trip_id and b.status in ('closed','cancelled')))
  with check (visibility='trip' and public.is_trip_member(trip_id));
create policy batch_parent_read on expected_access.expenses for select to batch_writer_20261221
  using (visibility='trip' and public.is_trip_member(trip_id));
create policy command_expense_lock on expected_access.expenses for update to settlement_command_20261221
  using (public.is_trip_member(trip_id) and (visibility='trip' or created_by=private.settlement_actor()))
  with check(false);
create policy command_expenses on expected_access.expenses for select to settlement_command_20261221, expense_editor_20261221,receipt_writer_20261221
  using (public.is_trip_member(trip_id) and (visibility='trip' or created_by=private.settlement_actor()));
create policy editor_change on expected_access.expenses for update to expense_editor_20261221
  using (public.trip_role(trip_id) in ('owner','editor') and (created_by=private.settlement_actor() or visibility='trip'));
create policy editor_private_create on expected_access.expenses for insert to expense_editor_20261221
  with check(visibility='private' and created_by=private.settlement_actor() and paid_by=created_by and public.trip_role(trip_id) in ('owner','editor'));
create policy editor_remove on expected_access.expenses for delete to expense_editor_20261221
  using (created_by=private.settlement_actor() and public.trip_role(trip_id) in ('owner','editor'));
create policy erasure_parent_delete on expected_access.expenses for delete to expense_eraser_20261221
  using (created_by=(select target from private.expense_erasure_scope where transaction_id=pg_current_xact_id_if_assigned()));
create policy erasure_parent_read on expected_access.expenses for select to expense_eraser_20261221
  using (id in (select unnest(parents) from private.expense_erasure_scope where transaction_id=pg_current_xact_id_if_assigned()));
create policy erasure_parent_repair on expected_access.expenses for update to expense_eraser_20261221
  using (id in (select unnest(parents) from private.expense_erasure_scope where transaction_id=pg_current_xact_id_if_assigned()));
create policy profile_visible on expected_access.expenses for select to profile_reader_20261221
  using (trip_id in (select trip_id from public.trip_members where user_id=(select private.settlement_actor()) and status='accepted') and (visibility='trip' or (created_by=(select private.settlement_actor()) and paid_by=(select private.settlement_actor()))));
create policy receipt_payer on expected_access.expenses for update to receipt_writer_20261221
  using (visibility='trip' and paid_by=private.settlement_actor() and public.is_trip_member(trip_id));
create policy settlement_visible on expected_access.expenses for select to settlement_reader_20261221
  using (trip_id in (select m.trip_id from public.trip_members m where m.user_id=(select private.settlement_actor()) and m.status='accepted') and (visibility='trip' or created_by=(select private.settlement_actor())));
create policy batch_guard_participant on expected_access.expense_participants for select to batch_guard_20261221
  using (exists (select from public.expenses e where e.id = expense_participants.expense_id));
create policy command_share_lock on expected_access.expense_participants for update to settlement_command_20261221
  using (exists (select from public.expenses e where e.id = expense_participants.expense_id))
  with check(false);
create policy command_shares on expected_access.expense_participants for select to settlement_command_20261221, expense_editor_20261221,receipt_writer_20261221
  using (exists (select from public.expenses e where e.id = expense_participants.expense_id));
create policy editor_split_delete on expected_access.expense_participants for delete to expense_editor_20261221
  using (exists (select from public.expenses e where e.id = expense_participants.expense_id and e.visibility = 'trip' and public.trip_role(e.trip_id) in ('owner', 'editor')));
create policy editor_split_insert on expected_access.expense_participants for insert to expense_editor_20261221
  with check (exists (select from public.expenses e where e.id = expense_participants.expense_id and e.visibility = 'trip' and public.trip_role(e.trip_id) in ('owner', 'editor')));
create policy erasure_share_delete on expected_access.expense_participants for delete to expense_eraser_20261221
  using (user_id=(select target from private.expense_erasure_scope where transaction_id=pg_current_xact_id_if_assigned()));
create policy erasure_share_read on expected_access.expense_participants for select to expense_eraser_20261221
  using (user_id=(select target from private.expense_erasure_scope where transaction_id=pg_current_xact_id_if_assigned()));
create policy profile_own_share on expected_access.expense_participants for select to profile_reader_20261221
  using (user_id = (select private.settlement_actor()) and exists (select from public.expenses e where e.id = expense_participants.expense_id));
create policy receipt_payer_share on expected_access.expense_participants for update to receipt_writer_20261221
  using (exists (select from public.expenses e where e.id = expense_participants.expense_id and e.visibility = 'trip' and e.paid_by = private.settlement_actor()));
create policy settlement_participants on expected_access.expense_participants for select to settlement_reader_20261221
  using (exists (select from public.expenses e where e.id = expense_participants.expense_id));

-- The two sets partition every policy on these tables. A mixed-role policy,
-- an unknown role or an extra permissive policy cannot slip between them.
create function pg_temp.policy_set(source_schema name, target name, client boolean)
returns jsonb language sql stable as $$
  select coalesce(jsonb_agg(jsonb_build_array(policyname, cmd, roles, permissive, qual, with_check)
    order by policyname), '[]'::jsonb)
  from pg_catalog.pg_policies
  where schemaname = source_schema and tablename = target
    and (roles && array['public','anon','authenticated']::name[]) = client;
$$;

select plan(17);
select is(pg_temp.policy_set('public', t, client), pg_temp.policy_set('expected_access', t, client),
  t::text || case when client then ' direct client policies' else ' internal policies' end)
from unnest(array['profiles','trips','expenses','expense_participants',
  'expense_items','expense_item_members','receipts']::name[]) as tables(t)
cross join (values (true), (false)) as audience(client)
order by t, client;

create temp view internal_roles as
  select distinct r.oid, r.rolcanlogin, r.rolinherit, r.rolsuper, r.rolcreaterole, r.rolbypassrls from pg_catalog.pg_policies p
  join pg_catalog.pg_roles r on r.rolname = any(p.roles)
  where p.schemaname = 'expected_access' and r.rolname not in ('anon','authenticated','public');

select ok((select count(*) = 12 and bool_and(not (rolcanlogin or rolinherit or rolsuper
    or rolcreaterole or rolbypassrls)) from internal_roles),
  'all twelve internal owners are isolated and subject to RLS');

select ok(not exists (
  with recursive reachable(roleid) as (
    select oid from pg_catalog.pg_roles where rolname in ('anon','authenticated')
    union
    select m.roleid from pg_catalog.pg_auth_members m join reachable r on r.roleid = m.member
  )
  select from reachable join internal_roles on oid = roleid
), 'no direct or transitive client membership in an internal role');

-- SET ROLE is checked against the session user, not current_user. Testing it
-- after SET LOCAL ROLE anon in a postgres session would test postgres instead.
select ok((select count(*) = 24 and bool_and(
    not pg_has_role(c.oid, r.oid, 'USAGE') and not pg_has_role(c.oid, r.oid, 'SET'))
  from pg_catalog.pg_roles c cross join internal_roles r
  where c.rolname in ('anon','authenticated')),
  'neither client can inherit or SET ROLE to any internal owner');

select * from finish();
rollback;
