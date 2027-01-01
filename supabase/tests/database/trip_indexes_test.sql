begin;

-- A partial index counts only when it leaves out nothing but nulls.
create temp view leading_columns as
  select i.indrelid::regclass::text as table_name, a.attname::text as column_name, i.indexrelid
  from pg_catalog.pg_index i
  join pg_catalog.pg_attribute a on a.attrelid = i.indrelid and a.attnum = i.indkey[0]
  where i.indisvalid and (i.indpred is null
    or pg_get_expr(i.indpred, i.indrelid) = format('(%I IS NOT NULL)', a.attname));

select plan(2);

select is_empty($$
  select table_name, column_name from (values
    ('trip_members', 'user_id'), ('schedules', 'trip_id'), ('places', 'trip_id'), ('photos', 'trip_id'),
    ('expenses', 'trip_id'), ('shopping_items', 'trip_id'), ('schedule_votes', 'trip_id'), ('trip_stops', 'trip_id'),
    ('schedule_votes', 'schedule_id'), ('personal_visit_destinations', 'journey_id')
  ) as read(table_name, column_name)
  except select table_name, column_name from leading_columns
$$, 'every list the app opens has an index that begins with its filter');

select is_empty($$
  select c.conrelid::regclass::text, a.attname::text
  from pg_catalog.pg_constraint c
  join pg_catalog.pg_attribute a on a.attrelid = c.conrelid and a.attnum = c.conkey[1]
  where c.contype = 'f' and c.confrelid in ('public.schedules'::regclass, 'public.places'::regclass, 'public.receipts'::regclass)
    and c.conrelid in ('public.expenses'::regclass, 'public.schedules'::regclass, 'public.photos'::regclass)
  except select table_name, column_name from leading_columns
$$, 'deleting a schedule, place or receipt finds what points at it by index');

select * from finish();
rollback;
