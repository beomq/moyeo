import { readdir } from "node:fs/promises";
import { join } from "node:path";
import { z } from "../../../apps/web/node_modules/zod/index.js";

const migrationNameSchema = z.string().regex(/^\d{12}_[a-z0-9_]+\.sql$/);

export const PLATFORM_SCAFFOLD = `
create extension if not exists pgcrypto;
create schema auth;
create table auth.users (
  id uuid primary key, email varchar, raw_user_meta_data jsonb
);
create function auth.uid() returns uuid language sql stable as $$
  select coalesce(
    nullif(current_setting('request.jwt.claim.sub', true), ''),
    (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')
  )::uuid
$$;
create schema storage;
create table storage.buckets (
  id text primary key, name text not null unique, owner uuid,
  created_at timestamptz default now(), updated_at timestamptz default now(),
  public boolean default false, file_size_limit bigint,
  allowed_mime_types text[], owner_id text
);
create table storage.objects (
  id uuid primary key default gen_random_uuid(), bucket_id text, name text,
  owner uuid, created_at timestamptz default now(),
  updated_at timestamptz default now(), last_accessed_at timestamptz default now(),
  metadata jsonb, path_tokens text[], version text, owner_id text,
  user_metadata jsonb
);
alter table storage.objects enable row level security;
grant usage on schema public, storage to anon, authenticated, service_role;
grant all on storage.buckets, storage.objects to anon, authenticated, service_role;
alter default privileges in schema public grant all on tables to anon, authenticated, service_role;
alter default privileges in schema storage grant all on tables to anon, authenticated, service_role;
create function storage.foldername(name text) returns text[]
language sql immutable as $$
  select (string_to_array(name, '/'))[
    1:array_length(string_to_array(name, '/'), 1) - 1
  ]
$$;
create schema supabase_migrations;
create table supabase_migrations.schema_migrations (
  version text primary key, statements text[], name text
);
`;

export async function listPreTargetMigrations(
	directory: string,
	targetVersion: string,
): Promise<readonly string[]> {
	return (await readdir(directory))
		.filter((name) => migrationNameSchema.safeParse(name).success)
		.filter((name) => name.slice(0, 12) < targetVersion)
		.sort()
		.map((name) => join(directory, name));
}
