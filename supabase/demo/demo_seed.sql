-- DEMO ONLY: builds an invented district by calling the real API functions as invented users, week by week.
-- Every name, place and number made here is invented. Never run this on a real (production) database.
create schema if not exists demo;

create or replace function demo.uid(p_email text) returns uuid language sql as $$ select id from auth.users where email = p_email $$;
create or replace function demo.act(p_email text) returns void language plpgsql as $$
begin perform set_config('request.jwt.claims', jsonb_build_object('sub', demo.uid(p_email), 'role', 'authenticated')::text, true); end $$;
create or replace function demo.call(p_email text, p_fn text, p jsonb) returns jsonb language plpgsql as $$
declare r jsonb;
begin
  perform demo.act(p_email);
  execute format('select public.%I($1)', p_fn) into r using p || jsonb_build_object('mutation_id', gen_random_uuid());
  return r;
end $$;

create or replace function demo.add_user(p_email text, p_name text, p_role public.app_role, p_district uuid, p_upazila uuid, p_corner uuid) returns uuid
language plpgsql as $$
declare v uuid;
begin
  insert into public.invitations(email, full_name, role, district_id, upazila_id, corner_id) values (p_email, p_name, p_role, p_district, p_upazila, p_corner)
  on conflict (email) do nothing;
  insert into auth.users(email, encrypted_password) values (p_email, auth.demo_hash(p_email, 'demo1234')) returning id into v;
  return v;
end $$;

-- rows for one count: cn/dn children, cx/dx given an antibiotic, nw entries "not written"
create or replace function demo.make_rows(cn int, cx int, dn int, dx int, nw int, start_ref int, special text) returns jsonb language plpgsql as $$
declare r jsonb := '[]'::jsonb; j int; seq int := 0; med text; nwl int := nw;
  cab text[] := array['azithromycin','amoxicillin','cefixime','azithromycin','amoxicillin','ciprofloxacin','other_antibiotic'];
  dab text[] := array['metronidazole','ciprofloxacin','azithromycin'];
  pc int[] := array[1,3,10,14,22,27]; pd int[] := array[3,6,12,15]; ac int[]; ad int[];
begin
  if special = 'C16' then ac := array[3,5,7,9,12,15,17,19,24,26,29]; ad := array[2,6,9,13,18];
  else
    select array_agg(g) into ac from generate_series(1, cn) g where floor(g * cx::numeric / cn) > floor((g - 1) * cx::numeric / cn);
    select array_agg(g) into ad from generate_series(1, dn) g where floor(g * dx::numeric / dn) > floor((g - 1) * dx::numeric / dn);
  end if;
  for j in 1..cn loop
    seq := seq + 1;
    med := case when j = any(coalesce(ac, '{}')) then cab[1 + (j % 7)] when nwl > 0 and j % 3 = 2 then 'not_written' else 'none' end;
    if med = 'not_written' then nwl := nwl - 1; end if;
    if special = 'C16' and j = 3 then med := 'azithromycin'; end if;
    r := r || jsonb_build_object('id', gen_random_uuid(), 'seq', seq, 'illness', 'cough_cold', 'medicine', med, 'is_pick', j = any(pc), 'ref', (start_ref + j)::text);
  end loop;
  for j in 1..dn loop
    seq := seq + 1;
    med := case when j = any(coalesce(ad, '{}')) then dab[1 + (j % 3)] when nwl > 0 and j % 2 = 0 then 'not_written' else 'none' end;
    if med = 'not_written' then nwl := nwl - 1; end if;
    if special = 'C16' and j = 6 then med := 'ciprofloxacin'; end if;
    r := r || jsonb_build_object('id', gen_random_uuid(), 'seq', seq, 'illness', 'diarrhoea', 'medicine', med, 'is_pick', j = any(pd), 'ref', (start_ref + 30 + j)::text);
  end loop;
  for j in 1..10 loop
    seq := seq + 1;
    r := r || jsonb_build_object('id', gen_random_uuid(), 'seq', seq, 'illness', 'pneumonia', 'medicine', case when j = 7 then 'azithromycin' else 'amoxicillin' end, 'is_pick', false);
  end loop;
  return r;
end $$;

create or replace function demo.visit(p_task uuid, p_email text, p_date date, p_result text, p_reason text, p_action text, p_parent_ok int) returns jsonb
language plpgsql as $$
declare t public.tasks; rc public.counts; parents jsonb := '[]'::jsonb; recount jsonb := '[]'::jsonb; k int; pr record;
begin
  select * into t from public.tasks where id = p_task;
  for k in 1..5 loop
    parents := parents || case when k <= p_parent_ok
      then jsonb_build_object('illness','cough_cold','medicine','none','ref',(900 + k)::text,'register_illness','cough_cold','register_medicine','none')
      else jsonb_build_object('illness','cough_cold','medicine','amoxicillin','ref',(900 + k)::text,'register_illness','cough_cold','register_medicine','none') end;
  end loop;
  select * into rc from public.counts where corner_id = t.corner_id and released_at is not null and week_start + 7 <= p_date order by week_start desc limit 1;
  for pr in select pk.id, r.illness, r.medicine from public.picks pk join public.count_rows r on r.id = pk.row_id
            where pk.count_id = rc.id and pk.assigned_to = 'supervisor' loop
    recount := recount || jsonb_build_object('pick_id', pr.id, 'illness', pr.illness, 'medicine', pr.medicine);
  end loop;
  return demo.call(p_email, 'aw_save_visit', jsonb_build_object('id', gen_random_uuid(), 'task_id', t.id, 'visit_date', p_date,
    'parent_checks', parents, 'recount', recount, 'result', p_result, 'reason', p_reason, 'action_text', p_action));
end $$;

create or replace function demo.seed(p_today date default null) returns text language plpgsql as $$
declare
  today date := coalesce(p_today, (now() at time zone 'Asia/Dhaka')::date);
  w16 date := app.last_ended_week(today);
  w1 date := w16 - 105;
  d uuid; up uuid; fac uuid; cid uuid; k int; wi int; w date; sat date; r jsonb; c record; t record; pk record;
  codes text[] := array['DH','A','B','C','D','E','F','G','H'];
  -- invented figures for weeks 9 to 16 (children given an antibiotic without indication), from the walkthrough page
  cx int[] := array[[5,4,6,5,4,5,6,5],[4,5,3,4,5,4,3,4],[6,5,6,7,6,5,6,5],[7,8,7,8,8,8,11,12],[3,4,4,3,6,5,4,3],[5,6,5,6,5,6,5,6],[6,7,6,5,7,6,11,7],[4,4,5,4,3,5,4,4],[3,4,3,4,3,4,5,6]];
  dx int[] := array[[3,2,3,3,2,3,3,2],[2,3,2,2,3,2,2,3],[3,3,4,3,3,4,3,3],[4,5,4,5,4,5,6,5],[2,2,3,2,4,3,2,1],[3,4,3,4,3,3,4,3],[4,3,4,3,4,3,4,4],[7,8,6,7,8,7,8,8],[2,1,2,2,1,2,2,2]];
  off int[] := array[0,1,-1,0,1,-1,0,0];
  cn int; dn int; vx int; vd int; nw int; start_ref int; special text; corner_ids uuid[] := '{}'; cnt_id uuid; answers jsonb; m date; vdate date;
  pn int; cc int;
begin
  if exists (select 1 from public.districts where is_demo) then return 'demo already present'; end if;
  perform setseed(0.42);
  insert into public.districts(name_en, name_bn, pilot_start, is_demo, settings)
  values ('Demo district (invented)', 'ডেমো জেলা (কাল্পনিক)', w1, true, '{"allow_current_week": true, "auto_send_cards": false}'::jsonb) returning id into d;
  for k in 1..9 loop
    insert into public.upazilas(district_id, name_en, name_bn)
    values (d, case when k = 1 then 'District HQ' else 'Upazila ' || codes[k] end, case when k = 1 then 'জেলা সদর' else 'উপজেলা ' || codes[k] end) returning id into up;
    insert into public.facilities(upazila_id, district_id, name_en, name_bn, kind)
    values (up, d, case when k = 1 then 'District hospital' else 'UHC ' || codes[k] end, case when k = 1 then 'জেলা হাসপাতাল' else 'UHC ' || codes[k] end,
            case when k = 1 then 'DH' else 'UHC' end) returning id into fac;
    insert into public.corners(facility_id, upazila_id, district_id, name_en, name_bn)
    values (fac, up, d, case when k = 1 then 'District hospital' else 'UHC ' || codes[k] end, case when k = 1 then 'জেলা হাসপাতাল' else 'UHC ' || codes[k] end) returning id into cid;
    corner_ids := corner_ids || cid;
    perform demo.add_user('counter.' || lower(codes[k]) || '@demo.aw', 'Counter ' || codes[k] || ' (invented)', 'counter', d, up, cid);
    perform demo.add_user('checker.' || lower(codes[k]) || '@demo.aw', 'Checker ' || codes[k] || ' (invented)', 'checker', d, up, cid);
    perform demo.add_user('uhfpo.' || lower(codes[k]) || '@demo.aw', 'UH&FPO ' || codes[k] || ' (invented)', 'uhfpo', d, up, null);
    perform demo.add_user('provider.' || lower(codes[k]) || '@demo.aw', 'Corner provider ' || codes[k] || ' (invented)', 'corner_provider', d, up, cid);
    perform demo.add_user('mo.' || lower(codes[k]) || '@demo.aw', 'Medical officer ' || codes[k] || ' (invented)', 'supervisor', d, up, null);
  end loop;
  perform demo.add_user('civil.surgeon@demo.aw', 'Civil surgeon (invented)', 'civil_surgeon', d, null, null);
  perform demo.add_user('admin@demo.aw', 'District admin (invented)', 'admin', d, null, null);

  for wi in 1..16 loop
    w := w1 + (wi - 1) * 7; sat := w + 7;
    perform set_config('aw.today', sat::text, true);
    -- first Saturday of a month: the counter types last month's two DHIS2 numbers
    if extract(day from sat) <= 7 then
      m := (date_trunc('month', sat) - interval '1 month')::date;
      for k in 1..9 loop
        pn := case when k = 1 then 150 when k = 9 then 60 else 120 end + ((wi + k) % 5) - 2;
        cc := case when k = 1 then 700 when k = 9 then 300 else 580 end + ((wi * 3 + k) % 9) - 4;
        if codes[k] = 'F' and m = (date_trunc('month', w16 + 7) - interval '1 month')::date then pn := 210; cc := 490; end if;
        perform demo.call('counter.' || lower(codes[k]) || '@demo.aw', 'aw_enter_dhis2', jsonb_build_object('corner_id', corner_ids[k], 'month', m, 'pneumonia', pn, 'cough_cold', cc));
      end loop;
    end if;
    for k in 1..9 loop
      cn := case when k = 9 then 18 else 30 end; dn := case when k = 9 then 12 else 20 end;
      if wi <= 8 then vx := case when k = 9 then 3 else 5 end + off[wi]; vd := case when k = 9 then 2 else 3 end;
      else vx := cx[k][wi - 8]; vd := dx[k][wi - 8]; end if;
      nw := case when codes[k] = 'B' and wi = 16 then 11 else 1 end;
      special := case when codes[k] = 'C' and wi = 16 then 'C16' else null end;
      start_ref := case when special = 'C16' then 1378 else 1000 + ((k * 137 + wi * 440) % 4000) + 177 end;
      cnt_id := gen_random_uuid();
      r := demo.call('counter.' || lower(codes[k]) || '@demo.aw', 'aw_submit_count', jsonb_build_object(
        'id', cnt_id, 'corner_id', corner_ids[k], 'week_start', w, 'mode', 'serial',
        'first_serial', case when special = 'C16' then 1201 else start_ref - 177 end,
        'last_serial', case when special = 'C16' then 1640 else start_ref + 262 end,
        'start_serial', start_ref, 'rows_looked', cn + dn + 25, 'syrup_bottles', case when codes[k] = 'D' then 48 - (wi % 2) else 40 + ((wi * 7 + k * 3) % 15) end,
        'rows', demo.make_rows(cn, vx, dn, vd, nw, start_ref, special)));
      if special = 'C16' then   -- match the worked example in the proposal (serials 1381 ... 1423)
        update public.picks set assigned_to = case when ref in ('1381','1388','1400','1414','1423') then 'checker' else 'supervisor' end where count_id = cnt_id;
      end if;
      select coalesce(jsonb_agg(jsonb_build_object('pick_id', pk2.id,
          'illness', case when special = 'C16' and pk2.ref = '1423' then 'other' else rr.illness::text end,
          'medicine', case when special = 'C16' and pk2.ref = '1400' then 'amoxicillin'
                           when codes[k] = 'E' and wi = 12 and pk2.rn = 1 then (case when rr.medicine = 'none' then 'amoxicillin' else 'none' end)
                           else rr.medicine::text end)), '[]'::jsonb)
        into answers
        from (select p.*, row_number() over (order by p.ref) rn from public.picks p where p.count_id = cnt_id and p.assigned_to = 'checker') pk2
        join public.count_rows rr on rr.id = pk2.row_id;
      r := demo.call('checker.' || lower(codes[k]) || '@demo.aw', 'aw_submit_check', jsonb_build_object('id', gen_random_uuid(), 'count_id', cnt_id, 'answers', answers));
      -- the two people agree the right entries from the register
      for pk in select a.id, a.ref, a.counter_illness, a.counter_medicine from public.check_answers a join public.checks ch on ch.id = a.check_id
                where ch.count_id = cnt_id and not a.match loop
        perform demo.call('counter.' || lower(codes[k]) || '@demo.aw', 'aw_resolve_difference', jsonb_build_object('answer_id', pk.id,
          'final_illness', pk.counter_illness, 'final_medicine', case when pk.ref = '1400' then 'amoxicillin' else pk.counter_medicine::text end));
      end loop;
    end loop;
    if wi = 8 then perform demo.call('admin@demo.aw', 'aw_admin_lock_baseline', '{}'::jsonb); end if;
    -- the UH&FPO sends each corner its card; the UHC C provider taps "received"
    for t in select k2.id, k2.corner_id, k2.week_start from public.cards k2 where k2.week_start = w and k2.status = 'draft' loop
      continue when t.week_start = w16 and t.corner_id = corner_ids[4];
      perform demo.call('uhfpo.' || lower(codes[array_position(corner_ids, t.corner_id)]) || '@demo.aw', 'aw_send_card', jsonb_build_object('card_id', t.id));
      if t.corner_id = corner_ids[4] then
        perform demo.call('provider.c@demo.aw', 'aw_acknowledge', jsonb_build_object('item_type', 'card', 'item_id', t.id));
      end if;
    end loop;
    -- visits that were due before this Saturday
    for t in select * from public.tasks where status = 'open' and due_date < sat order by due_date loop
      k := array_position(corner_ids, t.corner_id);
      continue when codes[k] = 'F' and t.kind = 'monthly_visit' and t.month = date_trunc('month', w16 + 7 - 28)::date;  -- left overdue on purpose
      vdate := case when t.kind = 'red_flag' then least(t.due_date - 4, sat - 1) else least(t.due_date, sat - 1) end;
      if t.kind = 'red_flag' then
        perform demo.visit(t.id, 'uhfpo.' || lower(codes[k]) || '@demo.aw', vdate, 'real_prescribing', 'training_gap',
          'Went through the IMCI chart for diarrhoea together; refresher training booked.', 4);
      elsif t.kind = 'monthly_visit' then
        perform demo.visit(t.id, 'uhfpo.' || lower(codes[k]) || '@demo.aw', vdate, 'nothing_found', null, 'Card on the wall; staff could say what it showed.', case when k % 3 = 0 then 4 else 5 end);
      end if;
    end loop;
  end loop;
  -- after the last count: the days up to today
  perform set_config('aw.today', today::text, true);
  for t in select * from public.tasks where status = 'open' and kind = 'monthly_visit' and due_date < today order by due_date loop
    k := array_position(corner_ids, t.corner_id);
    continue when codes[k] = 'F' and t.month = date_trunc('month', w16 + 7 - 28)::date;
    if codes[k] = 'C' then
      perform demo.call('uhfpo.c@demo.aw', 'aw_assign_task', jsonb_build_object('task_id', t.id, 'assignee_id', demo.uid('mo.c@demo.aw')));
      perform demo.visit(t.id, 'mo.c@demo.aw', t.due_date, 'nothing_found', null, 'Card on the wall.', 5);
    else
      perform demo.visit(t.id, 'uhfpo.' || lower(codes[k]) || '@demo.aw', t.due_date, 'nothing_found', null, 'Card on the wall.', 5);
    end if;
  end loop;
  perform set_config('aw.today', '', true);
  perform set_config('request.jwt.claims', '', true);
  return 'demo district created: weeks ' || w1 || ' to ' || w16;
end $$;
