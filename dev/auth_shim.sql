-- LOCAL TESTING AND DEMO ONLY. Supabase already provides all of this; never run this file on Supabase.
-- It imitates Supabase's auth schema so the same migrations run on plain PostgreSQL and in the browser demo.
create schema if not exists auth;
create table if not exists auth.users (
  id uuid primary key default gen_random_uuid(),
  email text unique,
  encrypted_password text,
  created_at timestamptz default now()
);
create or replace function auth.uid() returns uuid language sql stable as $$
  select coalesce(nullif(current_setting('request.jwt.claim.sub', true), ''),
                  (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub'))::uuid
$$;
do $$ begin create role anon nologin; exception when duplicate_object then null; end $$;
do $$ begin create role authenticated nologin; exception when duplicate_object then null; end $$;
-- demo and test passwords only (Supabase stores real passwords itself)
create or replace function auth.demo_hash(p_email text, p_password text) returns text language sql immutable as $$
  select encode(sha256(convert_to(lower(p_email) || ':' || p_password, 'UTF8')), 'hex')
$$;
grant usage on schema auth to anon, authenticated;
grant execute on function auth.uid() to anon, authenticated;
grant usage on schema public to anon, authenticated;
