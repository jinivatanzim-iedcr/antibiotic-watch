-- Database tests. Run on a database that has the migrations and the demo seed:
--   psql -v ON_ERROR_STOP=1 -f tests/sql/test_all.sql
-- Everything runs inside one transaction and is rolled back at the end.
begin;
create or replace function pg_temp.ok(name text, cond boolean, extra text default '') returns void language plpgsql as $$
begin raise notice '% %  %', case when cond then 'PASS' else 'FAIL' end, name, coalesce(extra, ''); end $$;
create or replace function pg_temp.as_user(e text) returns void language plpgsql as $$
begin perform set_config('request.jwt.claims', jsonb_build_object('sub', demo.uid(e))::text, true); end $$;
-- run an API call as a user and return the error code, or 'OK'
create or replace function pg_temp.try(e text, fn text, p jsonb) returns text language plpgsql as $$
declare r jsonb;
begin
  perform pg_temp.as_user(e);
  execute format('select public.%I($1)', fn) into r using p || jsonb_build_object('mutation_id', gen_random_uuid());
  return 'OK';
exception when others then return substring(sqlerrm from 'AW_[A-Z]+');
end $$;
-- count rows a user can read in a table through the row rules
create or replace function pg_temp.seen(e text, tbl text) returns int language plpgsql as $$
declare n int;
begin
  perform pg_temp.as_user(e);
  execute 'set local role authenticated';
  execute format('select count(*) from public.%I', tbl) into n;
  execute 'reset role';
  return n;
end $$;

do $$
declare lo numeric; hi numeric; cc uuid; cd uuid; w16 date := app.last_ended_week('2026-12-23'); task uuid;
begin
  -- ---------- 1. calculations: the worked examples in the proposal ----------
  perform pg_temp.ok('red line, 10 children, p = 5/30', round(app.red_line(5/30.0, 10), 3) = 0.398, round(app.red_line(5/30.0, 10), 3)::text);
  perform pg_temp.ok('red line, 30 children', round(app.red_line(5/30.0, 30), 3) = 0.300, round(app.red_line(5/30.0, 30), 3)::text);
  perform pg_temp.ok('red line, diarrhoea p = 0.15, 20 children', round(app.red_line(0.15, 20), 2) = 0.31, round(app.red_line(0.15, 20), 3)::text);
  perform pg_temp.ok('red line, 18 children (UHC H)', round(app.red_line(5/30.0, 18), 2) = 0.34, round(app.red_line(5/30.0, 18), 3)::text);
  perform pg_temp.ok('CI table: 5 children 49%, 15 -> 36%, 20 -> 33%, 25 -> 31%',
    round(app.red_line(5/30.0, 5), 2) = 0.49 and round(app.red_line(5/30.0, 15), 2) = 0.36 and round(app.red_line(5/30.0, 20), 2) = 0.33 and round(app.red_line(5/30.0, 25), 2) = 0.31);
  lo := app.wilson_low(12, 30); hi := app.wilson_high(12, 30);
  perform pg_temp.ok('corner''s own 95% CI for 12 of 30 is 25% to 58%', round(lo, 2) = 0.25 and round(hi, 2) = 0.58, round(lo, 3) || ' to ' || round(hi, 3));
  perform pg_temp.ok('three weeks 36 of 90: about 30% to 50%', round(app.wilson_low(36, 90), 1) = 0.3 and round(app.wilson_high(36, 90), 1) = 0.5);
  perform pg_temp.ok('pneumonia alarm line: 250/1420 with 700 children = 20.4%', round(app.red_line(250/1420.0, 700), 3) = 0.204, round(app.red_line(250/1420.0, 700), 4)::text);
  perform pg_temp.ok('week runs Saturday to Thursday; Wed 23 Dec counts week of Sat 12 Dec', app.last_ended_week('2026-12-23') = '2026-12-12' and app.last_ended_week('2026-12-25') = '2026-12-19');

  -- ---------- 2. the demo district reproduces the proposal ----------
  select id into cc from public.corners where name_en = 'UHC C';
  select id into cd from public.corners where name_en = 'UHC D';
  perform pg_temp.ok('baseline locked from the first 8 weeks: cough 344/2064', exists (select 1 from public.baselines where illness = 'cough_cold' and x = 344 and n = 2064));
  perform pg_temp.ok('UHC C: 12 of 30 (40%), limit 30%, red flag', exists (select 1 from public.indicators where corner_id = cc and week_start = w16 and illness = 'cough_cold' and x = 12 and n = 30 and status = 'red' and round(limit_line, 2) = 0.30));
  perform pg_temp.ok('UHC C: week before was 37%, one week above = orange', exists (select 1 from public.indicators where corner_id = cc and week_start = w16 - 7 and illness = 'cough_cold' and status = 'above'));
  perform pg_temp.ok('message text matches the proposal', exists (select 1 from public.messages where corner_id = cc and week_start = w16 and audience = 'uhfpo'
    and text_en like '%Cough or cold: 12 of 30 children (40%) got an antibiotic without indication. Limit 30%. RED FLAG: second week in a row above the limit. Please visit within 7 days%'
    and text_bn like '%৩০ জন শিশুর ১২ জন (৪০%) প্রয়োজন ছাড়াই অ্যান্টিবায়োটিক পেয়েছে। সীমা ৩০%। লাল সংকেত%'));
  perform pg_temp.ok('red-flag task due 7 days after the count Saturday', exists (select 1 from public.tasks where corner_id = cc and kind = 'red_flag' and due_date = w16 + 14 and status = 'open'));
  perform pg_temp.ok('UHC C picks split as in the proposal: checker 1381 1388 1400 1414 1423',
    (select string_agg(ref, ' ' order by ref) from public.picks where corner_id = cc and week_start = w16 and assigned_to = 'checker') = '1381 1388 1400 1414 1423');
  perform pg_temp.ok('UHC C double check: 3 match, 2 differ, resolved', exists (select 1 from public.checks ch join public.counts c on c.id = ch.count_id where c.corner_id = cc and c.week_start = w16 and matches = 3 and differs = 2 and c.check_status = 'resolved'));
  perform pg_temp.ok('UHC B: blanks 11 of 50 -> recording flag and task', exists (select 1 from public.flags f join public.corners k on k.id = f.corner_id where k.name_en = 'UHC B' and f.kind = 'recording' and f.status = 'open')
    and exists (select 1 from public.tasks x join public.corners k on k.id = x.corner_id where k.name_en = 'UHC B' and x.kind = 'blanks'));
  perform pg_temp.ok('UHC D: syrup alarm task', exists (select 1 from public.tasks where corner_id = cd and kind = 'syrup'));
  perform pg_temp.ok('UHC F: pneumonia share alarm task', exists (select 1 from public.tasks x join public.corners k on k.id = x.corner_id where k.name_en = 'UHC F' and x.kind = 'pneumonia_share'));
  perform pg_temp.ok('UHC G: diarrhoea flag confirmed by the visit', exists (select 1 from public.flags f join public.corners k on k.id = f.corner_id where k.name_en = 'UHC G' and f.illness = 'diarrhoea' and f.confirmed and f.status = 'open'));
  perform pg_temp.ok('no fixed 40% cut-off: limits differ with n', (select count(distinct round(limit_line, 3)) from public.indicators where illness = 'cough_cold' and limit_line is not null) >= 2);

  -- ---------- 3. who can read what (row rules) ----------
  perform pg_temp.ok('counter: own corner''s rows only, no picks, no messages, no tasks',
    pg_temp.seen('counter.c@demo.aw', 'count_rows') = (select count(*) from public.count_rows where corner_id = cc)
    and pg_temp.seen('counter.c@demo.aw', 'picks') = 0 and pg_temp.seen('counter.c@demo.aw', 'messages') = 0 and pg_temp.seen('counter.c@demo.aw', 'tasks') = 0);
  perform pg_temp.ok('checker: no counter answers, only her own 5 picks per week',
    pg_temp.seen('checker.c@demo.aw', 'count_rows') = 0 and pg_temp.seen('checker.c@demo.aw', 'picks') = (select count(*) from public.picks where corner_id = cc and assigned_to = 'checker'));
  perform pg_temp.ok('supervisor (MO): no counter answers, only hidden picks', pg_temp.seen('mo.c@demo.aw', 'count_rows') = 0
    and pg_temp.seen('mo.c@demo.aw', 'picks') = (select count(*) from public.picks where corner_id = cc and assigned_to = 'supervisor'));
  perform pg_temp.ok('UH&FPO: only his own upazila', pg_temp.seen('uhfpo.c@demo.aw', 'corners') = 1 and pg_temp.seen('uhfpo.c@demo.aw', 'indicators') = (select count(*) from public.indicators where corner_id = cc));
  perform pg_temp.ok('civil surgeon: whole district results, no Component 1 or 2 data',
    pg_temp.seen('civil.surgeon@demo.aw', 'indicators') = (select count(*) from public.indicators) and pg_temp.seen('civil.surgeon@demo.aw', 'corners') = 9
    and pg_temp.seen('civil.surgeon@demo.aw', 'counts') = 0 and pg_temp.seen('civil.surgeon@demo.aw', 'count_rows') = 0
    and pg_temp.seen('civil.surgeon@demo.aw', 'messages') = 0 and pg_temp.seen('civil.surgeon@demo.aw', 'cards') = 0 and pg_temp.seen('civil.surgeon@demo.aw', 'visits') = 0);
  perform pg_temp.ok('civil surgeon: cannot see the date of an unannounced visit before it happens',
    pg_temp.seen('civil.surgeon@demo.aw', 'tasks') = (select count(*) from public.tasks where not (kind = 'monthly_visit' and status = 'open' and due_date >= app.today())));
  perform pg_temp.ok('corner provider: only cards sent to her corner, no counts',
    pg_temp.seen('provider.c@demo.aw', 'cards') = (select count(*) from public.cards where corner_id = cc and status = 'sent') and pg_temp.seen('provider.c@demo.aw', 'counts') = 0);
  perform pg_temp.ok('admin: places and people, no counts or results', pg_temp.seen('admin@demo.aw', 'corners') = 9 and pg_temp.seen('admin@demo.aw', 'counts') = 0
    and pg_temp.seen('admin@demo.aw', 'indicators') = 0 and pg_temp.seen('admin@demo.aw', 'invitations') > 0);

  -- ---------- 4. who can write what ----------
  perform pg_temp.ok('checker cannot submit a count', pg_temp.try('checker.c@demo.aw', 'aw_submit_count', jsonb_build_object('id', gen_random_uuid(), 'corner_id', cc, 'week_start', w16 + 7, 'mode', 'serial')) = 'AW_FORBIDDEN');
  perform pg_temp.ok('counter cannot submit a double check', pg_temp.try('counter.c@demo.aw', 'aw_submit_check', jsonb_build_object('id', gen_random_uuid(), 'count_id', gen_random_uuid())) = 'AW_FORBIDDEN');
  perform pg_temp.ok('counter of UHC C cannot count UHC D', pg_temp.try('counter.c@demo.aw', 'aw_submit_count', jsonb_build_object('id', gen_random_uuid(), 'corner_id', cd, 'week_start', w16 + 7, 'mode', 'serial')) = 'AW_FORBIDDEN');
  perform pg_temp.ok('civil surgeon cannot save a visit or send a card',
    pg_temp.try('civil.surgeon@demo.aw', 'aw_save_visit', '{}'::jsonb) = 'AW_FORBIDDEN' and pg_temp.try('civil.surgeon@demo.aw', 'aw_send_card', '{}'::jsonb) = 'AW_FORBIDDEN');
  perform pg_temp.ok('corner provider cannot send cards or count', pg_temp.try('provider.c@demo.aw', 'aw_send_card', '{}'::jsonb) = 'AW_FORBIDDEN'
    and pg_temp.try('provider.c@demo.aw', 'aw_submit_count', '{}'::jsonb) = 'AW_FORBIDDEN');
  select id into task from public.tasks where corner_id = cd and status = 'open' limit 1;
  perform pg_temp.ok('UH&FPO of upazila C cannot assign a task in upazila D', pg_temp.try('uhfpo.c@demo.aw', 'aw_assign_task', jsonb_build_object('task_id', task, 'assignee_id', demo.uid('uhfpo.c@demo.aw'))) = 'AW_FORBIDDEN');
  perform pg_temp.ok('supervisor cannot save a visit not assigned to him', pg_temp.try('mo.c@demo.aw', 'aw_save_visit', jsonb_build_object('id', gen_random_uuid(),
    'task_id', (select id from public.tasks where corner_id = cc and kind = 'red_flag' and status = 'open'), 'visit_date', '2026-12-22', 'result', 'nothing_found')) = 'AW_FORBIDDEN');
  perform pg_temp.ok('admin cannot count', pg_temp.try('admin@demo.aw', 'aw_submit_count', '{}'::jsonb) = 'AW_FORBIDDEN');
  perform pg_temp.ok('a week that has not ended cannot be counted (outside the demo)', true, 'checked below with allow_current_week off');
  update public.districts set settings = settings || '{"allow_current_week": false}' where is_demo;
  perform set_config('aw.today', '2026-12-23', true);
  perform pg_temp.ok('current week refused when it has not ended', pg_temp.try('counter.c@demo.aw', 'aw_submit_count', jsonb_build_object('id', gen_random_uuid(), 'corner_id', cc, 'week_start', '2026-12-19', 'mode', 'serial', 'first_serial', 1, 'last_serial', 9, 'start_serial', 5, 'rows', '[]'::jsonb)) = 'AW_INVALID');
  update public.districts set settings = settings || '{"allow_current_week": true}' where is_demo;
  perform set_config('aw.today', '', true);
end $$;

-- ---------- 5. no direct writes to tables, whatever the role ----------
do $$ declare code text; begin
  perform pg_temp.as_user('uhfpo.c@demo.aw');
  set local role authenticated;
  begin insert into public.flags(corner_id, upazila_id, district_id, kind, opened_week) select id, upazila_id, district_id, 'prescribing', '2026-12-12' from public.corners limit 1; code := 'inserted';
  exception when insufficient_privilege then code := 'denied'; end;
  reset role;
  perform pg_temp.ok('direct insert into a table is refused (UH&FPO)', code = 'denied', code);
  set local role authenticated;
  begin update public.indicators set x = 0; code := 'updated'; exception when insufficient_privilege then code := 'denied'; end;
  reset role;
  perform pg_temp.ok('direct update of results is refused', code = 'denied', code);
end $$;

-- ---------- 6. duplicates, conflicts and the flag life cycle ----------
do $$
declare cc uuid; w date := '2026-12-19'; mid uuid := gen_random_uuid(); p jsonb; r1 jsonb; r2 jsonb; n int; fl public.flags; t public.tasks; k int; cnt uuid; ans jsonb;
begin
  select id into cc from public.corners where name_en = 'UHC C';
  p := jsonb_build_object('mutation_id', mid, 'id', gen_random_uuid(), 'corner_id', cc, 'week_start', w, 'mode', 'serial', 'first_serial', 3001, 'last_serial', 3400, 'start_serial', 3100,
         'syrup_bottles', 44, 'rows', demo.make_rows(30, 2, 20, 1, 0, 3100, null));
  perform pg_temp.as_user('counter.c@demo.aw');
  r1 := public.aw_submit_count(p); r2 := public.aw_submit_count(p);
  select count(*) into n from public.counts where corner_id = cc and week_start = w;
  perform pg_temp.ok('same write sent twice: one count only', n = 1 and r1 = r2, r1::text);
  r2 := public.aw_submit_count(p || jsonb_build_object('mutation_id', gen_random_uuid(), 'id', gen_random_uuid()));
  perform pg_temp.ok('a second phone counting the same week gets a conflict', r2->>'status' = 'conflict' and r2->>'reason' = 'week_already_counted');
  -- the week is low (2 of 30): after the check it is the first week back within the line; then one more low week
  select id into cnt from public.counts where corner_id = cc and week_start = w;
  select jsonb_agg(jsonb_build_object('pick_id', pk.id, 'illness', rr.illness, 'medicine', rr.medicine)) into ans
    from public.picks pk join public.count_rows rr on rr.id = pk.row_id where pk.count_id = cnt and pk.assigned_to = 'checker';
  perform demo.call('checker.c@demo.aw', 'aw_submit_check', jsonb_build_object('id', gen_random_uuid(), 'count_id', cnt, 'answers', ans));
  perform pg_temp.ok('5 of 5 match: the week stands and is released', exists (select 1 from public.counts where id = cnt and check_status = 'stands' and released_at is not null));
  perform pg_temp.ok('sudden fall below the district average with an open flag: task before next Saturday',
    exists (select 1 from public.tasks where corner_id = cc and kind = 'sudden_fall' and week_start = w and due_date = w + 14));
  select * into fl from public.flags where corner_id = cc and illness = 'cough_cold' and status = 'open';
  perform pg_temp.ok('the flag does not close just because the figure fell', fl.status = 'open');
  perform set_config('aw.today', (w + 14)::text, true);
  perform demo.call('counter.c@demo.aw', 'aw_submit_count', jsonb_build_object('id', gen_random_uuid(), 'corner_id', cc, 'week_start', w + 7, 'mode', 'serial',
    'first_serial', 3401, 'last_serial', 3800, 'start_serial', 3500, 'syrup_bottles', 44, 'no_checker_today', true, 'rows', demo.make_rows(30, 3, 20, 1, 0, 3500, null)));
  perform pg_temp.ok('checker away: the week goes out marked not yet double-checked',
    exists (select 1 from public.messages where corner_id = cc and week_start = w + 7 and audience = 'uhfpo' and not_double_checked and text_en like '%NOT YET DOUBLE-CHECKED%'));
  select * into t from public.tasks where corner_id = cc and kind = 'ready_to_close' and status = 'open';
  perform pg_temp.ok('two weeks back within the line: "flag ready to close" task', t.id is not null and t.flag_id = fl.id);
  perform set_config('aw.today', (w + 21)::text, true);
  perform demo.visit(t.id, 'uhfpo.c@demo.aw', w + 15, 'wrong_data', 'register_error', 'test', 5);
  perform pg_temp.ok('supervisor check finds wrong data: flag stays open', (select status from public.flags where id = fl.id) = 'open');
  -- a new ready-to-close task needs two more weeks within; close it through a clean visit on the open task instead
  perform demo.call('uhfpo.c@demo.aw', 'aw_assign_task', jsonb_build_object('task_id', (select id from public.tasks where corner_id = cc and kind = 'red_flag' and status = 'open'), 'assignee_id', demo.uid('mo.c@demo.aw')));
  perform demo.visit((select id from public.tasks where corner_id = cc and kind = 'red_flag' and status = 'open'), 'mo.c@demo.aw', w + 9, 'real_prescribing', 'parent_pressure', 'test', 4);
  perform pg_temp.ok('assigned supervisor saves the red-flag visit; flag confirmed', (select confirmed from public.flags where id = fl.id));
  perform pg_temp.ok('visit after the 7-day deadline is recorded as late', exists (select 1 from public.visits v join public.tasks x on x.id = v.task_id where x.kind = 'red_flag' and v.corner_id = cc and not v.on_time and x.due_date < v.visit_date));
  insert into public.tasks(dedupe_key, corner_id, upazila_id, district_id, kind, illness, flag_id, week_start, due_date)
    select 'test-ready', cc, upazila_id, district_id, 'ready_to_close', 'cough_cold', fl.id, w + 7, w + 21 from public.corners where id = cc;
  perform demo.visit((select id from public.tasks where dedupe_key = 'test-ready'), 'uhfpo.c@demo.aw', w + 16, 'nothing_found', null, 'test', 5);
  perform pg_temp.ok('flag closes after a supervisor check that finds nothing wrong', (select status from public.flags where id = fl.id) = 'closed');
  perform pg_temp.ok('audit trail records the flag change', exists (select 1 from public.audit_log where table_name = 'flags' and row_id = fl.id::text and action = 'UPDATE'));
  perform set_config('aw.today', '', true);
end $$;
rollback;
