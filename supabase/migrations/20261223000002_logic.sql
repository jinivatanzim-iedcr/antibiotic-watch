-- Antibiotic Watch: helpers, calculations, flags, tasks, messages
-- All calculations follow the proposal "Antibiotic Watch at the IMCI corner" (22 Dec 2026).

-- ================= basic helpers =================
create or replace function app.today() returns date language sql stable as $$
  -- Bangladesh date. 'aw.today' can be set only inside the database (tests, demo); the API cannot set it.
  select coalesce(nullif(current_setting('aw.today', true), '')::date, (now() at time zone 'Asia/Dhaka')::date)
$$;

create or replace function app.me() returns public.profiles language sql stable security definer set search_path = public as $$
  select * from public.profiles where user_id = auth.uid() and active
$$;
create or replace function app.role() returns public.app_role language sql stable security definer set search_path = public as $$
  select role from public.profiles where user_id = auth.uid() and active
$$;
create or replace function app.corner() returns uuid language sql stable security definer set search_path = public as $$
  select corner_id from public.profiles where user_id = auth.uid() and active
$$;
create or replace function app.upazila() returns uuid language sql stable security definer set search_path = public as $$
  select upazila_id from public.profiles where user_id = auth.uid() and active
$$;
create or replace function app.district() returns uuid language sql stable security definer set search_path = public as $$
  select district_id from public.profiles where user_id = auth.uid() and active
$$;

create or replace function app.require(p_roles public.app_role[]) returns public.profiles
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles;
begin
  if auth.uid() is null then raise exception 'AW_AUTH: not signed in'; end if;
  select * into me from public.profiles where user_id = auth.uid() and active;
  if not found then raise exception 'AW_FORBIDDEN: no active role for this account'; end if;
  if not (me.role = any(p_roles)) then raise exception 'AW_FORBIDDEN: role % cannot do this', me.role; end if;
  return me;
end $$;

create or replace function app.setting(p_district uuid, p_key text, p_default numeric) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select (settings->>p_key)::numeric from public.districts where id = p_district), p_default)
$$;
create or replace function app.setting_bool(p_district uuid, p_key text, p_default boolean) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select (settings->>p_key)::boolean from public.districts where id = p_district), p_default)
$$;

-- Saturday on or before a date (the week runs Saturday to Thursday)
create or replace function app.week_of(d date) returns date language sql immutable as $$
  select d - ((extract(dow from d)::int + 1) % 7)
$$;
-- The most recent week that has ended (its Thursday has passed)
create or replace function app.last_ended_week(d date) returns date language sql immutable as $$
  select app.week_of(d - 6)
$$;

create or replace function app.is_abx(m public.medicine) returns boolean language sql immutable as $$
  select m in ('amoxicillin','azithromycin','cefixime','ciprofloxacin','metronidazole','other_antibiotic')
$$;
create or replace function app.is_access(m public.medicine) returns boolean language sql immutable as $$
  select m in ('amoxicillin','metronidazole')        -- WHO AWaRe Access group
$$;
create or replace function app.is_watch(m public.medicine) returns boolean language sql immutable as $$
  select m in ('azithromycin','cefixime','ciprofloxacin')   -- WHO AWaRe Watch group
$$;

-- Red line = top of the 95% confidence interval around the district average: p + 1.96 * sqrt(p(1-p)/n)
create or replace function app.red_line(p numeric, n int, z numeric default 1.96) returns numeric language sql immutable as $$
  select case when p is null or n is null or n <= 0 then null else least(1::numeric, p + z * sqrt(p * (1 - p) / n)) end
$$;
-- Wilson 95% interval for a corner's own proportion (shown beside each figure)
create or replace function app.wilson_low(x int, n int, z numeric default 1.96) returns numeric language sql immutable as $$
  select case when n is null or n <= 0 then null else greatest(0::numeric,
    ((x::numeric/n) + z*z/(2*n) - z*sqrt((x::numeric/n)*(1-x::numeric/n)/n + z*z/(4.0*n*n))) / (1 + z*z/n)) end
$$;
create or replace function app.wilson_high(x int, n int, z numeric default 1.96) returns numeric language sql immutable as $$
  select case when n is null or n <= 0 then null else least(1::numeric,
    ((x::numeric/n) + z*z/(2*n) + z*sqrt((x::numeric/n)*(1-x::numeric/n)/n + z*z/(4.0*n*n))) / (1 + z*z/n)) end
$$;

-- ================= text helpers (Bangla digits, week labels) =================
create or replace function app.bn(t text) returns text language sql immutable as $$
  select translate(t, '0123456789', '০১২৩৪৫৬৭৮৯')
$$;
create or replace function app.pct(v numeric) returns text language sql immutable as $$
  select case when v is null then '–' else round(v * 100)::int::text || '%' end
$$;
create or replace function app.mon_en(d date) returns text language sql immutable as $$
  select (array['Jan','Feb','Mar','Apr','May','Jun','Jul','Aug','Sep','Oct','Nov','Dec'])[extract(month from d)::int]
$$;
create or replace function app.mon_bn(d date) returns text language sql immutable as $$
  select (array['জানুয়ারি','ফেব্রুয়ারি','মার্চ','এপ্রিল','মে','জুন','জুলাই','আগস্ট','সেপ্টেম্বর','অক্টোবর','নভেম্বর','ডিসেম্বর'])[extract(month from d)::int]
$$;
create or replace function app.week_label_en(w date) returns text language sql immutable as $$
  select case when extract(month from w) = extract(month from w + 5)
    then extract(day from w)::int || ' to ' || extract(day from w + 5)::int || ' ' || app.mon_en(w)
    else extract(day from w)::int || ' ' || app.mon_en(w) || ' to ' || extract(day from w + 5)::int || ' ' || app.mon_en(w + 5) end
$$;
create or replace function app.week_label_bn(w date) returns text language sql immutable as $$
  select case when extract(month from w) = extract(month from w + 5)
    then app.bn(extract(day from w)::int || '–' || extract(day from w + 5)::int) || ' ' || app.mon_bn(w)
    else app.bn(extract(day from w)::int::text) || ' ' || app.mon_bn(w) || '–' || app.bn(extract(day from w + 5)::int::text) || ' ' || app.mon_bn(w + 5) end
$$;
create or replace function app.ord_en(k int) returns text language sql immutable as $$
  select case k when 2 then 'second' when 3 then 'third' when 4 then 'fourth' when 5 then 'fifth' else k || 'th' end
$$;
create or replace function app.ord_bn(k int) returns text language sql immutable as $$
  select case k when 2 then 'দ্বিতীয়' when 3 then 'তৃতীয়' when 4 then 'চতুর্থ' when 5 then 'পঞ্চম' else app.bn(k::text) || 'তম' end
$$;

-- ================= triggers: updated_at, audit trail, new users =================
create or replace function app.touch() returns trigger language plpgsql as $$
begin new.updated_at := now(); return new; end $$;

create or replace function app.audit() returns trigger language plpgsql security definer set search_path = public as $$
declare n jsonb; o jsonb; k text := coalesce(nullif(tg_argv[0], ''), 'id');
begin
  if tg_op = 'DELETE' then o := to_jsonb(old);
  elsif tg_op = 'UPDATE' then o := to_jsonb(old); n := to_jsonb(new);
    if (n - 'updated_at') = (o - 'updated_at') then return new; end if;
  else n := to_jsonb(new); end if;
  insert into public.audit_log(actor, table_name, row_id, action, old, new, upazila_id, district_id)
  values (auth.uid(), tg_table_name, coalesce(n, o) ->> k, tg_op, o, n,
          nullif(coalesce(n, o) ->> 'upazila_id', '')::uuid, nullif(coalesce(n, o) ->> 'district_id', '')::uuid);
  return coalesce(new, old);
end $$;

do $$ declare t text; begin
  foreach t in array array['districts','upazilas','facilities','corners','profiles','invitations','baselines','counts','count_rows','picks','checks','check_answers','indicators','weekly_quality','flags','tasks','visits','messages','cards','receipts','monthly_dhis2','sync_conflicts'] loop
    execute format('drop trigger if exists aw_touch on public.%I', t);
    execute format('create trigger aw_touch before update on public.%I for each row execute function app.touch()', t);
  end loop;
  foreach t in array array['districts','upazilas','facilities','corners','counts','checks','visits','tasks','flags','messages','cards','baselines'] loop
    execute format('drop trigger if exists aw_audit on public.%I', t);
    execute format('create trigger aw_audit after insert or update or delete on public.%I for each row execute function app.audit()', t);
  end loop;
  foreach t in array array['count_rows','check_answers'] loop
    execute format('drop trigger if exists aw_audit on public.%I', t);
    execute format('create trigger aw_audit after update or delete on public.%I for each row execute function app.audit()', t);
  end loop;
end $$;
drop trigger if exists aw_audit on public.profiles;
create trigger aw_audit after insert or update or delete on public.profiles for each row execute function app.audit('user_id');
drop trigger if exists aw_audit on public.invitations;
create trigger aw_audit after insert or update or delete on public.invitations for each row execute function app.audit('email');
drop trigger if exists aw_audit on public.monthly_dhis2;
create trigger aw_audit after insert or update or delete on public.monthly_dhis2 for each row execute function app.audit('corner_id');

create or replace function app.handle_new_user() returns trigger language plpgsql security definer set search_path = public as $$
declare inv public.invitations;
begin
  -- no used_at filter: a person whose account was deleted and who signs up again with the same invited email gets their role back
  select * into inv from public.invitations where email = lower(new.email);
  if found then
    insert into public.profiles(user_id, email, full_name, role, district_id, upazila_id, corner_id)
    values (new.id, lower(new.email), inv.full_name, inv.role, inv.district_id, inv.upazila_id, inv.corner_id)
    on conflict (user_id) do nothing;
    update public.invitations set used_at = now() where email = inv.email;
  end if;
  return new;
end $$;
drop trigger if exists aw_on_auth_user_created on auth.users;
create trigger aw_on_auth_user_created after insert on auth.users for each row execute function app.handle_new_user();

-- ================= idempotent writes =================
create or replace function app.mutation_seen(p jsonb) returns jsonb language sql stable security definer set search_path = public as $$
  select result from public.mutation_log where id = nullif(p->>'mutation_id','')::uuid and user_id = auth.uid()
$$;
create or replace function app.mutation_done(p jsonb, p_fn text, r jsonb) returns jsonb language plpgsql security definer set search_path = public as $$
begin
  if nullif(p->>'mutation_id','') is not null then
    insert into public.mutation_log(id, user_id, fn, result) values ((p->>'mutation_id')::uuid, auth.uid(), p_fn, r)
    on conflict (id) do nothing;
  end if;
  return r;
end $$;
create or replace function app.conflict(p jsonb, p_fn text, p_reason text, p_corner uuid, p_upazila uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare r jsonb := jsonb_build_object('status','conflict','reason',p_reason);
begin
  insert into public.sync_conflicts(user_id, corner_id, upazila_id, fn, reason, payload) values (auth.uid(), p_corner, p_upazila, p_fn, p_reason, p);
  return app.mutation_done(p, p_fn, r);
end $$;

-- ================= tasks =================
create or replace function app.add_task(p_corner uuid, p_kind public.task_kind, p_illness public.illness, p_flag uuid,
  p_week date, p_month date, p_due date, p_key text) returns uuid language plpgsql security definer set search_path = public as $$
declare c public.corners; tid uuid;
begin
  select * into c from public.corners where id = p_corner;
  insert into public.tasks(dedupe_key, corner_id, upazila_id, district_id, kind, illness, flag_id, week_start, month, due_date)
  values (p_key, p_corner, c.upazila_id, c.district_id, p_kind, p_illness, p_flag, p_week, p_month, p_due)
  on conflict (dedupe_key) do nothing returning id into tid;
  return tid;
end $$;

create or replace function app.ensure_monthly_task(p_corner uuid, p_week date) returns void
language plpgsql security definer set search_path = public as $$
declare m date := date_trunc('month', p_week + 7)::date; d date;
begin
  if exists (select 1 from public.tasks where corner_id = p_corner and kind = 'monthly_visit' and month = m) then return; end if;
  -- a random working day (Friday is the weekly holiday) after the count Saturday, within the same month
  select g::date into d from generate_series(greatest(p_week + 8, m), (m + interval '1 month' - interval '1 day')::date, interval '1 day') g
  where extract(dow from g) <> 5 order by random() limit 1;
  if d is null then d := (m + interval '1 month' - interval '1 day')::date; end if;
  perform app.add_task(p_corner, 'monthly_visit', null, null, null, m, d, 'monthly:' || p_corner || ':' || m);
end $$;

-- ================= weekly calculation =================
create or replace function app.recompute_week(p_corner uuid, p_week date) returns void
language plpgsql security definer set search_path = public as $$
declare c public.counts; i public.illness; v_n int; v_x int; v_prop numeric; b public.baselines; prev public.indicators;
  v_lim numeric; v_above boolean; v_run int; v_status text; z numeric;
begin
  select * into c from public.counts where corner_id = p_corner and week_start = p_week;
  if not found or c.released_at is null then return; end if;
  z := app.setting(c.district_id, 'z', 1.96);
  foreach i in array array['cough_cold','diarrhoea']::public.illness[] loop
    select count(*), count(*) filter (where app.is_abx(medicine)) into v_n, v_x
      from public.count_rows where count_id = c.id and illness = i and not excluded;
    v_prop := case when v_n > 0 then v_x::numeric / v_n end;
    select * into b from public.baselines where district_id = c.district_id and illness = i;
    select * into prev from public.indicators where corner_id = p_corner and week_start = p_week - 7 and illness = i;
    v_lim := app.red_line(b.p, v_n, z);
    if v_n = 0 then v_status := 'none'; v_above := null; v_run := 0;
    elsif b.p is null or p_week <= b.last_week then v_status := 'baseline'; v_above := null; v_run := 0;
    else
      v_above := v_prop > v_lim;
      if v_above then
        v_run := coalesce(case when prev.above then prev.run_above end, 0) + 1;
        v_status := case when v_run >= 2 then 'red' else 'above' end;
      else v_run := 0; v_status := 'within'; end if;
    end if;
    insert into public.indicators as t (corner_id, week_start, illness, upazila_id, district_id, n, x, prop, p_district, limit_line, ci_low, ci_high, above, run_above, status)
    values (p_corner, p_week, i, c.upazila_id, c.district_id, v_n, v_x, v_prop, b.p, v_lim,
            app.wilson_low(v_x, v_n, z), app.wilson_high(v_x, v_n, z), v_above, v_run, v_status)
    on conflict (corner_id, week_start, illness) do update set n = excluded.n, x = excluded.x, prop = excluded.prop,
      p_district = excluded.p_district, limit_line = excluded.limit_line, ci_low = excluded.ci_low, ci_high = excluded.ci_high,
      above = excluded.above, run_above = excluded.run_above, status = excluded.status
    where (t.n, t.x, t.p_district, t.status, t.run_above) is distinct from (excluded.n, excluded.x, excluded.p_district, excluded.status, excluded.run_above);
  end loop;

  insert into public.weekly_quality as q (corner_id, week_start, upazila_id, district_id, n_counted, not_written, blank_share, pneu_n, pneu_amox,
     abx_total, abx_access, abx_watch, abx_prop, syrup_bottles, check_matches, check_total, not_double_checked, check_status)
  select p_corner, p_week, c.upazila_id, c.district_id,
    count(*) filter (where illness <> 'pneumonia'),
    count(*) filter (where illness <> 'pneumonia' and medicine = 'not_written'),
    case when count(*) filter (where illness <> 'pneumonia') > 0 then
      (count(*) filter (where illness <> 'pneumonia' and medicine = 'not_written'))::numeric / count(*) filter (where illness <> 'pneumonia') end,
    count(*) filter (where illness = 'pneumonia'),
    count(*) filter (where illness = 'pneumonia' and medicine = 'amoxicillin'),
    count(*) filter (where illness <> 'pneumonia' and app.is_abx(medicine)),
    count(*) filter (where illness <> 'pneumonia' and app.is_access(medicine)),
    count(*) filter (where illness <> 'pneumonia' and app.is_watch(medicine)),
    case when count(*) filter (where illness <> 'pneumonia') > 0 then
      (count(*) filter (where illness <> 'pneumonia' and app.is_abx(medicine)))::numeric / count(*) filter (where illness <> 'pneumonia') end,
    c.syrup_bottles,
    (select matches from public.checks where count_id = c.id),
    (select matches + differs from public.checks where count_id = c.id),
    not exists (select 1 from public.checks where count_id = c.id),
    c.check_status
  from public.count_rows where count_id = c.id and not excluded
  on conflict (corner_id, week_start) do update set n_counted = excluded.n_counted, not_written = excluded.not_written,
    blank_share = excluded.blank_share, pneu_n = excluded.pneu_n, pneu_amox = excluded.pneu_amox, abx_total = excluded.abx_total,
    abx_access = excluded.abx_access, abx_watch = excluded.abx_watch, abx_prop = excluded.abx_prop, syrup_bottles = excluded.syrup_bottles,
    check_matches = excluded.check_matches, check_total = excluded.check_total, not_double_checked = excluded.not_double_checked,
    check_status = excluded.check_status
  where (q.n_counted, q.not_written, q.pneu_amox, q.abx_total, q.syrup_bottles, q.check_matches, q.not_double_checked, q.check_status)
     is distinct from (excluded.n_counted, excluded.not_written, excluded.pneu_amox, excluded.abx_total, excluded.syrup_bottles, excluded.check_matches, excluded.not_double_checked, excluded.check_status);
end $$;

-- Flags and tasks for one released week
create or replace function app.evaluate_week(p_corner uuid, p_week date) returns void
language plpgsql security definer set search_path = public as $$
declare c public.corners; i public.illness; ind public.indicators; prev public.indicators; fl public.flags;
  q public.weekly_quality; q4 public.weekly_quality; due date := p_week + 14;  -- count Saturday is p_week + 7; 7 days after that
begin
  select * into c from public.corners where id = p_corner;
  foreach i in array array['cough_cold','diarrhoea']::public.illness[] loop
    select * into ind from public.indicators where corner_id = p_corner and week_start = p_week and illness = i;
    if not found then continue; end if;
    select * into prev from public.indicators where corner_id = p_corner and week_start = p_week - 7 and illness = i;
    select * into fl from public.flags where corner_id = p_corner and illness = i and kind = 'prescribing' and status = 'open'
      order by opened_at desc limit 1;
    if ind.status = 'red' and fl.id is null
       and not exists (select 1 from public.flags f2 where f2.corner_id = p_corner and f2.illness = i and f2.kind = 'prescribing'
                       and f2.opened_week <= p_week and f2.closed_at >= (p_week + 7)::timestamptz) then
      -- (the not-exists stops a recalculation of an old week from re-opening a flag that already covered it)
      insert into public.flags(corner_id, upazila_id, district_id, illness, kind, opened_week)
      values (p_corner, c.upazila_id, c.district_id, i, 'prescribing', p_week) returning * into fl;
      perform app.add_task(p_corner, 'red_flag', i, fl.id, p_week, null, due, 'red_flag:' || fl.id);
    elsif fl.id is not null and p_week > fl.opened_week then
      -- sudden fall: an open flag, and this week falls below the district average straight after a week above the line
      if ind.prop is not null and ind.prop < ind.p_district and prev.status in ('above','red') then
        perform app.add_task(p_corner, 'sudden_fall', i, fl.id, p_week, null, due, 'fall:' || fl.id || ':' || p_week);
      end if;
      -- two weeks back within the line: the flag may close, after a supervisor check
      if ind.status = 'within' and prev.status = 'within' and prev.week_start > fl.opened_week
         and not exists (select 1 from public.tasks where flag_id = fl.id and kind = 'ready_to_close' and status = 'open') then
        perform app.add_task(p_corner, 'ready_to_close', i, fl.id, p_week, null, due, 'ready:' || fl.id || ':' || p_week);
      end if;
    end if;
  end loop;

  select * into q from public.weekly_quality where corner_id = p_corner and week_start = p_week;
  -- blanks: more than 20% of treatment entries not written
  if q.n_counted >= 5 and q.blank_share > app.setting(c.district_id, 'blank_alarm', 0.20) then
    if not exists (select 1 from public.flags where corner_id = p_corner and kind = 'recording' and status = 'open') then
      insert into public.flags(corner_id, upazila_id, district_id, illness, kind, opened_week)
      values (p_corner, c.upazila_id, c.district_id, null, 'recording', p_week) returning * into fl;
    else
      select * into fl from public.flags where corner_id = p_corner and kind = 'recording' and status = 'open' limit 1;
    end if;
    if not exists (select 1 from public.tasks where corner_id = p_corner and kind = 'blanks' and status = 'open') then
      perform app.add_task(p_corner, 'blanks', null, fl.id, p_week, null, due, 'blanks:' || p_corner || ':' || p_week);
    end if;
  end if;
  -- syrup: over four weeks the register shows half the antibiotics or fewer, but syrup issued stays about the same
  select * into q4 from public.weekly_quality where corner_id = p_corner and week_start = p_week - 21;
  if q.syrup_bottles is not null and q4.syrup_bottles is not null and q4.abx_prop >= app.setting(c.district_id, 'syrup_min_prop', 0.10)
     and q.abx_prop <= app.setting(c.district_id, 'syrup_drop_ratio', 0.5) * q4.abx_prop
     and q.syrup_bottles >= app.setting(c.district_id, 'syrup_stable_ratio', 0.8) * q4.syrup_bottles
     and not exists (select 1 from public.tasks where corner_id = p_corner and kind = 'syrup' and status = 'open') then
    perform app.add_task(p_corner, 'syrup', null, null, p_week, null, due, 'syrup:' || p_corner || ':' || p_week);
  end if;
end $$;

-- ================= card and messages =================
create or replace function app.illness_json(p_corner uuid, p_week date, p_ill public.illness) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object('n', i.n, 'x', i.x, 'prop', i.prop, 'limit', i.limit_line, 'p_district', i.p_district,
    'ci_low', i.ci_low, 'ci_high', i.ci_high, 'status', i.status, 'run', i.run_above,
    'flag_open', exists (select 1 from public.flags f where f.corner_id = p_corner and f.illness = p_ill and f.kind = 'prescribing'
                          and f.status = 'open' and f.opened_week <= p_week),
    'flag_new', exists (select 1 from public.flags f where f.corner_id = p_corner and f.illness = p_ill and f.kind = 'prescribing'
                          and f.opened_week = p_week),
    'trend', (select coalesce(jsonb_agg(jsonb_build_object('week', t.week_start, 'prop', t.prop, 'status', t.status, 'n', t.n) order by t.week_start), '[]'::jsonb)
              from public.indicators t where t.corner_id = p_corner and t.illness = p_ill and t.week_start > p_week - 56 and t.week_start <= p_week))
  from public.indicators i where i.corner_id = p_corner and i.week_start = p_week and i.illness = p_ill
$$;

create or replace function app.part_en(j jsonb, label text, long boolean) returns text language plpgsql immutable as $$
declare s text; st text := j->>'status';
begin
  if j is null or st = 'none' then return label || ': no children counted.'; end if;
  s := label || ': ' || (j->>'x') || ' of ' || (j->>'n') || case when long then ' children (' || app.pct((j->>'prop')::numeric) || ') got an antibiotic without indication.'
       else ' (' || app.pct((j->>'prop')::numeric) || ').' end;
  if st = 'baseline' then return s || ' No limit yet: the limit is set after the first 8 weeks.'; end if;
  if st = 'within' then s := s || ' Within the limit (' || app.pct((j->>'limit')::numeric) || ').';
  elsif st = 'above' then s := s || ' Limit ' || app.pct((j->>'limit')::numeric) || '. Above the limit this week (warning).';
  else s := s || ' Limit ' || app.pct((j->>'limit')::numeric) || '. RED FLAG: ' || app.ord_en((j->>'run')::int) || ' week in a row above the limit.';
    if (j->>'flag_new')::boolean then s := s || ' Please visit within 7 days and record what you find.'; end if;
  end if;
  if st <> 'red' and (j->>'flag_open')::boolean then s := s || ' The red flag stays open until a supervisor check.'; end if;
  return s;
end $$;

create or replace function app.part_bn(j jsonb, label text, long boolean) returns text language plpgsql immutable as $$
declare s text; st text := j->>'status';
begin
  if j is null or st = 'none' then return label || ': এই সপ্তাহে কোনো শিশু গোনা হয়নি।'; end if;
  s := label || ': ' || case when long then app.bn(j->>'n') || ' জন শিশুর ' || app.bn(j->>'x') || ' জন (' || app.bn(app.pct((j->>'prop')::numeric)) || ') প্রয়োজন ছাড়াই অ্যান্টিবায়োটিক পেয়েছে।'
       else app.bn(j->>'n') || ' জনের ' || app.bn(j->>'x') || ' জন (' || app.bn(app.pct((j->>'prop')::numeric)) || ')।' end;
  if st = 'baseline' then return s || ' এখনো সীমা নেই: প্রথম ৮ সপ্তাহ পরে সীমা ঠিক হবে।'; end if;
  if st = 'within' then s := s || ' সীমার মধ্যে (' || app.bn(app.pct((j->>'limit')::numeric)) || ')।';
  elsif st = 'above' then s := s || ' সীমা ' || app.bn(app.pct((j->>'limit')::numeric)) || '। এই সপ্তাহে সীমার উপরে (সতর্কতা)।';
  else s := s || ' সীমা ' || app.bn(app.pct((j->>'limit')::numeric)) || '। লাল সংকেত: পরপর ' || app.ord_bn((j->>'run')::int) || ' সপ্তাহ সীমার উপরে।';
    if (j->>'flag_new')::boolean then s := s || ' ৭ দিনের মধ্যে পরিদর্শন করে যা পেলেন লিখুন।'; end if;
  end if;
  if st <> 'red' and (j->>'flag_open')::boolean then s := s || ' সুপারভাইজারের যাচাইয়ের আগে লাল সংকেত বন্ধ হবে না।'; end if;
  return s;
end $$;

create or replace function app.make_outputs(p_corner uuid, p_week date) returns void
language plpgsql security definer set search_path = public as $$
declare c public.corners; cnt public.counts; jc jsonb; jd jsonb; ndc boolean; sat date := p_week + 7; payload jsonb;
  en text; bn text; pen text; pbn text; lim_en text; lim_bn text; auto_send boolean;
begin
  select * into cnt from public.counts where corner_id = p_corner and week_start = p_week;
  if not found or cnt.released_at is null then return; end if;
  select * into c from public.corners where id = p_corner;
  jc := app.illness_json(p_corner, p_week, 'cough_cold');
  jd := app.illness_json(p_corner, p_week, 'diarrhoea');
  ndc := not exists (select 1 from public.checks where count_id = cnt.id);
  auto_send := app.setting_bool(c.district_id, 'auto_send_cards', false);

  en := 'Antibiotic Watch · Saturday ' || extract(day from sat)::int || ' ' || app.mon_en(sat) || '. ' || c.name_en || ', IMCI corner, week '
        || app.week_label_en(p_week) || '. ' || case when ndc then 'NOT YET DOUBLE-CHECKED. ' else '' end
        || app.part_en(jc, 'Cough or cold', true) || ' ' || app.part_en(jd, 'Diarrhoea without blood', false)
        || ' IMCI advises no antibiotic for either illness.';
  bn := 'অ্যান্টিবায়োটিক ওয়াচ · শনিবার ' || app.bn(extract(day from sat)::int::text) || ' ' || app.mon_bn(sat) || '। '
        || coalesce(c.name_bn, c.name_en) || ', আইএমসিআই কর্নার, ' || app.week_label_bn(p_week) || '। '
        || case when ndc then 'এখনো দ্বিতীয়বার যাচাই হয়নি। ' else '' end
        || app.part_bn(jc, 'সর্দি-কাশি', true) || ' ' || app.part_bn(jd, 'রক্ত ছাড়া ডায়রিয়া', false)
        || ' আইএমসিআই অনুযায়ী এই দুই অসুখে অ্যান্টিবায়োটিক লাগে না।';

  pen := 'Antibiotic Watch · your IMCI corner card for ' || app.week_label_en(p_week) || ' is ready. '
        || 'Cough or cold: ' || coalesce(jc->>'x','0') || ' of ' || coalesce(jc->>'n','0') || ' (' || app.pct((jc->>'prop')::numeric) || ')'
        || case when jc->>'limit' is not null and jc->>'status' <> 'baseline' then ', limit ' || app.pct((jc->>'limit')::numeric) else '' end || '. '
        || 'Diarrhoea without blood: ' || coalesce(jd->>'x','0') || ' of ' || coalesce(jd->>'n','0') || ' (' || app.pct((jd->>'prop')::numeric) || ')'
        || case when jd->>'limit' is not null and jd->>'status' <> 'baseline' then ', limit ' || app.pct((jd->>'limit')::numeric) else '' end || '. '
        || case when coalesce((jc->>'flag_open')::boolean, false) or coalesce((jd->>'flag_open')::boolean, false) then 'A red flag is open; your supervisor will visit. ' else '' end
        || 'IMCI advises no antibiotic for either illness. Please tap Received.';
  pbn := 'অ্যান্টিবায়োটিক ওয়াচ · ' || app.week_label_bn(p_week) || ' সপ্তাহের কার্ড তৈরি। '
        || 'সর্দি-কাশি: ' || app.bn(coalesce(jc->>'n','0')) || ' জনের ' || app.bn(coalesce(jc->>'x','0')) || ' জন (' || app.bn(app.pct((jc->>'prop')::numeric)) || ')'
        || case when jc->>'limit' is not null and jc->>'status' <> 'baseline' then ', সীমা ' || app.bn(app.pct((jc->>'limit')::numeric)) else '' end || '। '
        || 'রক্ত ছাড়া ডায়রিয়া: ' || app.bn(coalesce(jd->>'n','0')) || ' জনের ' || app.bn(coalesce(jd->>'x','0')) || ' জন (' || app.bn(app.pct((jd->>'prop')::numeric)) || ')'
        || case when jd->>'limit' is not null and jd->>'status' <> 'baseline' then ', সীমা ' || app.bn(app.pct((jd->>'limit')::numeric)) else '' end || '। '
        || case when coalesce((jc->>'flag_open')::boolean, false) or coalesce((jd->>'flag_open')::boolean, false) then 'লাল সংকেত খোলা আছে; সুপারভাইজার পরিদর্শনে আসবেন। ' else '' end
        || 'আইএমসিআই অনুযায়ী এই দুই অসুখে অ্যান্টিবায়োটিক লাগে না। কার্ড পেলে "পেয়েছি" চাপুন।';

  insert into public.messages as m (corner_id, upazila_id, district_id, week_start, audience, text_en, text_bn, not_double_checked)
  values (p_corner, c.upazila_id, c.district_id, p_week, 'uhfpo', en, bn, ndc)
  on conflict (corner_id, week_start, audience) do update set text_en = excluded.text_en, text_bn = excluded.text_bn,
    not_double_checked = excluded.not_double_checked, version = m.version + 1
  where (m.text_en, m.text_bn) is distinct from (excluded.text_en, excluded.text_bn);

  insert into public.messages as m (corner_id, upazila_id, district_id, week_start, audience, text_en, text_bn, not_double_checked, status, sent_at)
  values (p_corner, c.upazila_id, c.district_id, p_week, 'corner', pen, pbn, ndc,
          case when auto_send then 'sent' else 'new' end, case when auto_send then now() end)
  on conflict (corner_id, week_start, audience) do update set text_en = excluded.text_en, text_bn = excluded.text_bn,
    not_double_checked = excluded.not_double_checked, version = m.version + 1
  where (m.text_en, m.text_bn) is distinct from (excluded.text_en, excluded.text_bn);

  payload := jsonb_build_object('corner_en', c.name_en, 'corner_bn', coalesce(c.name_bn, c.name_en), 'week_start', p_week,
    'count_saturday', sat, 'not_double_checked', ndc, 'cough_cold', jc, 'diarrhoea', jd);
  insert into public.cards as k (corner_id, upazila_id, district_id, week_start, payload, status, sent_at)
  values (p_corner, c.upazila_id, c.district_id, p_week, payload, case when auto_send then 'sent' else 'draft' end, case when auto_send then now() end)
  on conflict (corner_id, week_start) do update set payload = excluded.payload, version = k.version + 1
  where k.payload is distinct from excluded.payload;
end $$;

create or replace function app.recompute_from(p_corner uuid, p_week date) returns void
language plpgsql security definer set search_path = public as $$
declare w date;
begin
  for w in select week_start from public.counts where corner_id = p_corner and week_start >= p_week and released_at is not null order by week_start loop
    perform app.recompute_week(p_corner, w);
    perform app.evaluate_week(p_corner, w);
    perform app.make_outputs(p_corner, w);
  end loop;
end $$;

create or replace function app.release(p_count uuid) returns void language plpgsql security definer set search_path = public as $$
declare c public.counts;
begin
  update public.counts set released_at = coalesce(released_at, now()) where id = p_count returning * into c;
  perform app.recompute_from(c.corner_id, c.week_start);
  perform app.ensure_monthly_task(c.corner_id, c.week_start);
end $$;

-- Apply an agreed answer to a counted child (from the double check or the supervisor recount)
create or replace function app.correct_row(p_row uuid, p_ill public.check_illness, p_med public.medicine) returns void
language plpgsql security definer set search_path = public as $$
begin
  if p_ill = 'other' then
    update public.count_rows set excluded = true, corrected = true where id = p_row;
  else
    update public.count_rows set illness = p_ill::text::public.illness, medicine = p_med, excluded = false, corrected = true where id = p_row;
  end if;
end $$;

-- Pneumonia share: pneumonia / (pneumonia + cough or cold); alarm line = top of the 95% CI around the corner's first two months
create or replace function app.pneumonia_check(p_corner uuid, p_month date) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare d public.monthly_dhis2; base_months date[]; p0 numeric; n int; share numeric; line numeric; c public.corners;
begin
  select * into d from public.monthly_dhis2 where corner_id = p_corner and month = p_month;
  if not found then return null; end if;
  select * into c from public.corners where id = p_corner;
  n := d.pneumonia + d.cough_cold;
  share := case when n > 0 then d.pneumonia::numeric / n end;
  select array_agg(month order by month) into base_months from (select month from public.monthly_dhis2 where corner_id = p_corner order by month limit 2) s;
  if coalesce(array_length(base_months, 1), 0) < 2 or p_month = any(base_months) then
    return jsonb_build_object('month', p_month, 'pneumonia', d.pneumonia, 'cough_cold', d.cough_cold, 'share', share, 'baseline', true);
  end if;
  select sum(pneumonia)::numeric / nullif(sum(pneumonia + cough_cold), 0) into p0 from public.monthly_dhis2 where corner_id = p_corner and month = any(base_months);
  line := app.red_line(p0, n, app.setting(c.district_id, 'z', 1.96));
  return jsonb_build_object('month', p_month, 'pneumonia', d.pneumonia, 'cough_cold', d.cough_cold, 'share', share,
    'baseline', false, 'p0', p0, 'line', line, 'alarm', share > line);
end $$;
