-- Antibiotic Watch at the IMCI corner: core tables
-- Runs on Supabase (PostgreSQL 15+). Needs Supabase's auth schema (auth.users, auth.uid()).
-- No patient names, phone numbers or photos are stored anywhere in this schema.

create schema if not exists app;   -- internal helpers, not exposed through the API

-- ---------- types ----------
do $$ begin
  create type public.app_role as enum ('counter','checker','uhfpo','supervisor','civil_surgeon','corner_provider','admin');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public.illness as enum ('cough_cold','diarrhoea','pneumonia');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public.check_illness as enum ('cough_cold','diarrhoea','other');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public.medicine as enum ('none','amoxicillin','azithromycin','cefixime','ciprofloxacin','metronidazole','other_antibiotic','not_written');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public.task_kind as enum ('red_flag','sudden_fall','blanks','syrup','ready_to_close','monthly_visit','pneumonia_share');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public.visit_result as enum ('real_prescribing','recording','wrong_data','nothing_found');
exception when duplicate_object then null; end $$;
do $$ begin
  create type public.visit_reason as enum ('parent_pressure','breaths_not_counted','training_gap','blood_not_asked','stock_out','register_error','other');
exception when duplicate_object then null; end $$;

-- ---------- places ----------
create table if not exists public.districts (
  id uuid primary key default gen_random_uuid(),
  name_en text not null,
  name_bn text,
  pilot_start date,                       -- first week_start (a Saturday) of the pilot
  baseline_weeks int not null default 8,
  is_demo boolean not null default false, -- true only for the invented demo district
  settings jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.upazilas (
  id uuid primary key default gen_random_uuid(),
  district_id uuid not null references public.districts on delete cascade,
  name_en text not null,
  name_bn text,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.facilities (
  id uuid primary key default gen_random_uuid(),
  upazila_id uuid not null references public.upazilas on delete cascade,
  district_id uuid not null references public.districts on delete cascade,
  name_en text not null,
  name_bn text,
  kind text not null default 'UHC' check (kind in ('UHC','DH','other')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.corners (
  id uuid primary key default gen_random_uuid(),
  facility_id uuid not null references public.facilities on delete cascade,
  upazila_id uuid not null references public.upazilas on delete cascade,
  district_id uuid not null references public.districts on delete cascade,
  name_en text not null,
  name_bn text,
  has_serials boolean not null default true,
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ---------- people ----------
create table if not exists public.profiles (
  user_id uuid primary key references auth.users on delete cascade,
  email text,
  full_name text,
  role public.app_role not null,
  district_id uuid references public.districts,
  upazila_id uuid references public.upazilas,
  corner_id uuid references public.corners,
  language text not null default 'bn' check (language in ('bn','en')),
  active boolean not null default true,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- An Admin invites a person by email; the role is attached when that person first signs up.
create table if not exists public.invitations (
  email text primary key,
  full_name text,
  role public.app_role not null,
  district_id uuid not null references public.districts,
  upazila_id uuid references public.upazilas,
  corner_id uuid references public.corners,
  invited_by uuid,
  used_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ---------- red-line baseline ----------
create table if not exists public.baselines (
  district_id uuid not null references public.districts on delete cascade,
  illness public.illness not null check (illness in ('cough_cold','diarrhoea')),
  p numeric not null,           -- district average proportion from the first baseline weeks
  x int not null,
  n int not null,
  weeks int not null,
  first_week date,
  last_week date,
  locked_at timestamptz not null default now(),
  locked_by uuid,
  updated_at timestamptz not null default now(),
  primary key (district_id, illness)
);

-- ---------- weekly count ----------
create table if not exists public.counts (
  id uuid primary key,                       -- made on the phone, so a re-sent count is never duplicated
  corner_id uuid not null references public.corners,
  upazila_id uuid not null,
  district_id uuid not null,
  week_start date not null check (extract(dow from week_start) = 6),  -- a Saturday; the week runs Saturday to Thursday
  counter_id uuid not null,
  mode text not null check (mode in ('serial','date_row')),
  first_serial int,
  last_serial int,
  start_serial int,
  start_date date,
  start_row int,
  rows_looked int,
  syrup_bottles int check (syrup_bottles is null or syrup_bottles >= 0),
  no_checker_today boolean not null default false,
  check_status text not null default 'pending' check (check_status in ('pending','stands','needs_review','resolved')),
  released_at timestamptz,
  client_created_at timestamptz,
  device_id text,
  submitted_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (corner_id, week_start)
);

-- One row per counted child. No name, age or phone: only illness, medicine and, for 10 children, a register reference.
create table if not exists public.count_rows (
  id uuid primary key,
  count_id uuid not null references public.counts on delete cascade,
  corner_id uuid not null,
  upazila_id uuid not null,
  district_id uuid not null,
  seq int not null,
  illness public.illness not null,
  medicine public.medicine not null,
  ref text,                       -- register serial number (or date and row) for the 10 picked children only
  is_pick boolean not null default false,
  excluded boolean not null default false,   -- set when the double check agrees the child had another illness
  corrected boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (count_id, seq)
);

-- The 10 picked children, split at random: 5 for the weekly checker, 5 hidden for the supervisor.
create table if not exists public.picks (
  id uuid primary key default gen_random_uuid(),
  count_id uuid not null references public.counts on delete cascade,
  row_id uuid not null references public.count_rows on delete cascade,
  corner_id uuid not null,
  upazila_id uuid not null,
  district_id uuid not null,
  week_start date not null,
  ref text not null,
  assigned_to text not null check (assigned_to in ('checker','supervisor')),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.checks (
  id uuid primary key,
  count_id uuid not null unique references public.counts on delete cascade,
  corner_id uuid not null,
  upazila_id uuid not null,
  district_id uuid not null,
  week_start date not null,
  checker_id uuid not null,
  matches int not null,
  differs int not null,
  outcome text not null check (outcome in ('stands','needs_review')),
  submitted_at timestamptz not null default now(),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.check_answers (
  id uuid primary key default gen_random_uuid(),
  check_id uuid not null references public.checks on delete cascade,
  pick_id uuid not null references public.picks on delete cascade,
  corner_id uuid not null,
  upazila_id uuid not null,
  district_id uuid not null,
  week_start date not null,
  ref text not null,
  illness public.check_illness not null,     -- checker's answer
  medicine public.medicine not null,
  counter_illness public.illness not null,   -- counter's answer, kept for the agreement figure
  counter_medicine public.medicine not null,
  match boolean not null,
  resolved boolean not null default false,
  final_illness public.check_illness,
  final_medicine public.medicine,
  resolved_by uuid,
  resolved_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

-- ---------- results ----------
create table if not exists public.indicators (
  corner_id uuid not null,
  week_start date not null,
  illness public.illness not null check (illness in ('cough_cold','diarrhoea')),
  upazila_id uuid not null,
  district_id uuid not null,
  n int not null,
  x int not null,
  prop numeric,
  p_district numeric,
  limit_line numeric,
  ci_low numeric,
  ci_high numeric,
  above boolean,
  run_above int not null default 0,
  status text not null check (status in ('none','baseline','within','above','red')),
  updated_at timestamptz not null default now(),
  primary key (corner_id, week_start, illness)
);

create table if not exists public.weekly_quality (
  corner_id uuid not null,
  week_start date not null,
  upazila_id uuid not null,
  district_id uuid not null,
  n_counted int not null,
  not_written int not null,
  blank_share numeric,
  pneu_n int not null,
  pneu_amox int not null,
  abx_total int not null,
  abx_access int not null,
  abx_watch int not null,
  abx_prop numeric,
  syrup_bottles int,
  check_matches int,
  check_total int,
  not_double_checked boolean not null default true,
  check_status text,
  updated_at timestamptz not null default now(),
  primary key (corner_id, week_start)
);

create table if not exists public.flags (
  id uuid primary key default gen_random_uuid(),
  corner_id uuid not null,
  upazila_id uuid not null,
  district_id uuid not null,
  illness public.illness,
  kind text not null check (kind in ('prescribing','recording')),
  opened_week date not null,
  opened_at timestamptz not null default now(),
  status text not null default 'open' check (status in ('open','closed')),
  closed_at timestamptz,
  closed_visit_id uuid,
  confirmed boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.tasks (
  id uuid primary key default gen_random_uuid(),
  dedupe_key text unique,
  corner_id uuid not null,
  upazila_id uuid not null,
  district_id uuid not null,
  kind public.task_kind not null,
  illness public.illness,
  flag_id uuid references public.flags,
  week_start date,
  month date,
  due_date date not null,
  status text not null default 'open' check (status in ('open','done','cancelled')),
  assigned_to uuid,
  assigned_by uuid,
  assigned_at timestamptz,
  done_visit_id uuid,
  done_at timestamptz,
  on_time boolean,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.visits (
  id uuid primary key,
  task_id uuid not null references public.tasks,
  corner_id uuid not null,
  upazila_id uuid not null,
  district_id uuid not null,
  visit_date date not null,
  visitor_id uuid not null,
  recount_week date,
  parent_checks jsonb not null default '[]'::jsonb,
  parent_matches int not null default 0,
  parent_total int not null default 0,
  recount jsonb not null default '[]'::jsonb,
  recount_matches int not null default 0,
  recount_total int not null default 0,
  syrup_check jsonb,
  result public.visit_result not null,
  reason public.visit_reason,
  action_text text,
  on_time boolean not null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.messages (
  id uuid primary key default gen_random_uuid(),
  corner_id uuid not null,
  upazila_id uuid not null,
  district_id uuid not null,
  week_start date not null,
  audience text not null check (audience in ('uhfpo','corner')),
  text_en text not null,
  text_bn text not null,
  not_double_checked boolean not null default false,
  version int not null default 1,
  status text not null default 'new' check (status in ('new','sent')),
  sent_at timestamptz,
  sent_by uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (corner_id, week_start, audience)
);

create table if not exists public.cards (
  id uuid primary key default gen_random_uuid(),
  corner_id uuid not null,
  upazila_id uuid not null,
  district_id uuid not null,
  week_start date not null,
  payload jsonb not null,
  version int not null default 1,
  status text not null default 'draft' check (status in ('draft','sent')),
  sent_at timestamptz,
  sent_by uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (corner_id, week_start)
);

create table if not exists public.receipts (
  id uuid primary key default gen_random_uuid(),
  item_type text not null check (item_type in ('card','message')),
  item_id uuid not null,
  item_version int not null default 1,
  user_id uuid not null,
  corner_id uuid not null,
  upazila_id uuid not null,
  received_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  unique (item_type, item_id, user_id)
);

create table if not exists public.monthly_dhis2 (
  corner_id uuid not null,
  month date not null check (extract(day from month) = 1),
  upazila_id uuid not null,
  district_id uuid not null,
  pneumonia int not null check (pneumonia >= 0),
  cough_cold int not null check (cough_cold >= 0),
  entered_by uuid,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (corner_id, month)
);

-- ---------- sync and audit ----------
create table if not exists public.mutation_log (   -- makes every write idempotent: a phone can re-send safely
  id uuid primary key,
  user_id uuid not null,
  fn text not null,
  result jsonb,
  created_at timestamptz not null default now()
);

create table if not exists public.sync_conflicts (
  id uuid primary key default gen_random_uuid(),
  user_id uuid not null,
  corner_id uuid,
  upazila_id uuid,
  fn text not null,
  reason text not null,
  payload jsonb,
  resolved boolean not null default false,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create table if not exists public.audit_log (
  id bigserial primary key,
  at timestamptz not null default now(),
  actor uuid,
  table_name text not null,
  row_id text,
  action text not null,
  old jsonb,
  new jsonb,
  upazila_id uuid,
  district_id uuid
);

-- ---------- indexes ----------
create index if not exists counts_corner_week on public.counts (corner_id, week_start);
create index if not exists rows_count on public.count_rows (count_id);
create index if not exists picks_count on public.picks (count_id);
create index if not exists answers_check on public.check_answers (check_id);
create index if not exists tasks_upazila on public.tasks (upazila_id, status);
create index if not exists flags_corner on public.flags (corner_id, illness, status);
create index if not exists audit_upazila on public.audit_log (upazila_id, at);
do $$ declare t text; begin
  foreach t in array array['districts','upazilas','facilities','corners','profiles','invitations','baselines','counts','count_rows','picks','checks','check_answers','indicators','weekly_quality','flags','tasks','visits','messages','cards','receipts','monthly_dhis2','sync_conflicts'] loop
    execute format('create index if not exists %I on public.%I (updated_at)', t || '_updated', t);
  end loop;
end $$;
