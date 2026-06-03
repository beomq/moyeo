create policy "place_links_read" on public.place_links for select using (
  exists (select 1 from public.places where places.id = place_links.place_id and public.is_trip_member(places.trip_id))
);
create policy "place_links_insert_editor" on public.place_links for insert with check (
  exists (select 1 from public.places where places.id = place_links.place_id and public.trip_role(places.trip_id) in ('owner', 'editor'))
);
create policy "place_links_change_editor_owner" on public.place_links for update using (
  exists (select 1 from public.places where places.id = place_links.place_id and (public.trip_role(places.trip_id) = 'owner' or (public.trip_role(places.trip_id) = 'editor' and place_links.created_by = auth.uid())))
);
create policy "place_links_delete_editor_owner" on public.place_links for delete using (
  exists (select 1 from public.places where places.id = place_links.place_id and (public.trip_role(places.trip_id) = 'owner' or (public.trip_role(places.trip_id) = 'editor' and place_links.created_by = auth.uid())))
);

create policy "expenses_read" on public.expenses for select using (public.is_trip_member(trip_id));
create policy "expenses_insert_editor" on public.expenses for insert with check (public.trip_role(trip_id) in ('owner', 'editor'));
create policy "expenses_update_editor_owner" on public.expenses for update using (public.trip_role(trip_id) = 'owner' or (public.trip_role(trip_id) = 'editor' and created_by = auth.uid()));
create policy "expenses_delete_editor_owner" on public.expenses for delete using (public.trip_role(trip_id) = 'owner' or (public.trip_role(trip_id) = 'editor' and created_by = auth.uid()));

create policy "expense_participants_read" on public.expense_participants for select using (
  exists (select 1 from public.expenses where expenses.id = expense_participants.expense_id and public.is_trip_member(expenses.trip_id))
);
create policy "expense_participants_write_editor" on public.expense_participants for all using (
  exists (select 1 from public.expenses where expenses.id = expense_participants.expense_id and public.trip_role(expenses.trip_id) in ('owner', 'editor'))
) with check (
  exists (select 1 from public.expenses where expenses.id = expense_participants.expense_id and public.trip_role(expenses.trip_id) in ('owner', 'editor'))
);

create policy "expense_items_read" on public.expense_items for select using (
  exists (select 1 from public.expenses where expenses.id = expense_items.expense_id and public.is_trip_member(expenses.trip_id))
);
create policy "expense_items_write_editor" on public.expense_items for all using (
  exists (select 1 from public.expenses where expenses.id = expense_items.expense_id and public.trip_role(expenses.trip_id) in ('owner', 'editor'))
) with check (
  exists (select 1 from public.expenses where expenses.id = expense_items.expense_id and public.trip_role(expenses.trip_id) in ('owner', 'editor'))
);

create policy "expense_item_members_read" on public.expense_item_members for select using (
  exists (
    select 1 from public.expense_items
    join public.expenses on expenses.id = expense_items.expense_id
    where expense_items.id = expense_item_members.expense_item_id and public.is_trip_member(expenses.trip_id)
  )
);
create policy "expense_item_members_write_editor" on public.expense_item_members for all using (
  exists (
    select 1 from public.expense_items
    join public.expenses on expenses.id = expense_items.expense_id
    where expense_items.id = expense_item_members.expense_item_id and public.trip_role(expenses.trip_id) in ('owner', 'editor')
  )
) with check (
  exists (
    select 1 from public.expense_items
    join public.expenses on expenses.id = expense_items.expense_id
    where expense_items.id = expense_item_members.expense_item_id and public.trip_role(expenses.trip_id) in ('owner', 'editor')
  )
);

create policy "receipts_read" on public.receipts for select using (public.is_trip_member(trip_id));
create policy "receipts_insert_editor" on public.receipts for insert with check (public.trip_role(trip_id) in ('owner', 'editor'));
create policy "receipts_update_editor_owner" on public.receipts for update using (public.trip_role(trip_id) = 'owner' or (public.trip_role(trip_id) = 'editor' and created_by = auth.uid()));
create policy "receipts_delete_editor_owner" on public.receipts for delete using (public.trip_role(trip_id) = 'owner' or (public.trip_role(trip_id) = 'editor' and created_by = auth.uid()));

create policy "photos_read" on public.photos for select using (public.is_trip_member(trip_id));
create policy "photos_insert_editor" on public.photos for insert with check (public.trip_role(trip_id) in ('owner', 'editor'));
create policy "photos_update_editor_owner" on public.photos for update using (public.trip_role(trip_id) = 'owner' or (public.trip_role(trip_id) = 'editor' and uploaded_by = auth.uid()));
create policy "photos_delete_editor_owner" on public.photos for delete using (public.trip_role(trip_id) = 'owner' or (public.trip_role(trip_id) = 'editor' and uploaded_by = auth.uid()));
