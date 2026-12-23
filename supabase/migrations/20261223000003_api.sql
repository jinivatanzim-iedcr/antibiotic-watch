-- Antibiotic Watch: the only ways the app can write data.
-- Every function checks the caller's role and place, and takes a mutation_id so a phone can re-send safely.

-- ---------- Component 1: weekly count (counter) ----------
create or replace function public.aw_submit_count(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles; seen jsonb; cr public.corners; w date := (p->>'week_start')::date; cid uuid := (p->>'id')::uuid;
  existing public.counts; r jsonb; k_cough int; k_dia int; k_pneu int; k_pick int; t date := app.today(); latest date;
begin
  seen := app.mutation_seen(p); if seen is not null then return seen; end if;
  me := app.require(array['counter']::public.app_role[]);
  select * into cr from public.corners where id = (p->>'corner_id')::uuid and active;
  if not found or cr.id is distinct from me.corner_id then raise exception 'AW_FORBIDDEN: you can count only your own corner'; end if;
  if extract(dow from w) <> 6 then raise exception 'AW_INVALID: week must start on a Saturday'; end if;
  latest := case when app.setting_bool(cr.district_id, 'allow_current_week', false) then app.week_of(t) else app.last_ended_week(t) end;
  if w > latest then raise exception 'AW_INVALID: this week has not ended yet'; end if;

  select * into existing from public.counts where id = cid;
  if found then return app.mutation_done(p, 'aw_submit_count', jsonb_build_object('status','ok','count_id',cid,'check_status',existing.check_status)); end if;
  select * into existing from public.counts where corner_id = cr.id and week_start = w;
  if found then return app.conflict(p, 'aw_submit_count', 'week_already_counted', cr.id, cr.upazila_id); end if;

  select count(*) filter (where e->>'illness' = 'cough_cold'), count(*) filter (where e->>'illness' = 'diarrhoea'),
         count(*) filter (where e->>'illness' = 'pneumonia'), count(*) filter (where (e->>'is_pick')::boolean)
    into k_cough, k_dia, k_pneu, k_pick from jsonb_array_elements(coalesce(p->'rows','[]'::jsonb)) e;
  if k_cough > 30 or k_dia > 20 or k_pneu > 10 then raise exception 'AW_INVALID: more children than the count allows (30, 20, 10)'; end if;
  if k_pick > 10 then raise exception 'AW_INVALID: at most 10 picked children'; end if;
  if exists (select 1 from jsonb_array_elements(coalesce(p->'rows','[]'::jsonb)) e where (e->>'is_pick')::boolean
             and (e->>'illness' = 'pneumonia' or coalesce(trim(e->>'ref'),'') = '')) then
    raise exception 'AW_INVALID: each picked child needs a register reference, and only cough/cold or diarrhoea children can be picked';
  end if;
  if p->>'mode' = 'serial' and not ((p->>'first_serial')::int <= (p->>'start_serial')::int and (p->>'start_serial')::int <= (p->>'last_serial')::int) then
    raise exception 'AW_INVALID: starting serial must lie between the first and last serial numbers';
  end if;
  if p->>'mode' = 'date_row' and not ((p->>'start_date')::date between w and w + 5) then
    raise exception 'AW_INVALID: starting date must fall in the counted week';
  end if;

  insert into public.counts(id, corner_id, upazila_id, district_id, week_start, counter_id, mode, first_serial, last_serial, start_serial,
    start_date, start_row, rows_looked, syrup_bottles, no_checker_today, client_created_at, device_id)
  values (cid, cr.id, cr.upazila_id, cr.district_id, w, me.user_id, p->>'mode', (p->>'first_serial')::int, (p->>'last_serial')::int,
    (p->>'start_serial')::int, (p->>'start_date')::date, (p->>'start_row')::int, (p->>'rows_looked')::int, (p->>'syrup_bottles')::int,
    coalesce((p->>'no_checker_today')::boolean, false), (p->>'client_created_at')::timestamptz, left(p->>'device_id', 80));

  insert into public.count_rows(id, count_id, corner_id, upazila_id, district_id, seq, illness, medicine, ref, is_pick)
  select (e->>'id')::uuid, cid, cr.id, cr.upazila_id, cr.district_id, (e->>'seq')::int, (e->>'illness')::public.illness,
         (e->>'medicine')::public.medicine, case when (e->>'is_pick')::boolean then left(trim(e->>'ref'), 40) end, coalesce((e->>'is_pick')::boolean, false)
  from jsonb_array_elements(coalesce(p->'rows','[]'::jsonb)) e;

  -- split the picked children at random: half for the weekly checker, half hidden for the supervisor
  insert into public.picks(count_id, row_id, corner_id, upazila_id, district_id, week_start, ref, assigned_to)
  select cid, s.id, cr.id, cr.upazila_id, cr.district_id, w, s.ref, case when s.rn <= ceil(s.k / 2.0) then 'checker' else 'supervisor' end
  from (select id, ref, row_number() over (order by random()) rn, count(*) over () k from public.count_rows where count_id = cid and is_pick) s;

  if coalesce((p->>'no_checker_today')::boolean, false) then perform app.release(cid); end if;
  r := jsonb_build_object('status','ok','count_id',cid,'check_status','pending','released', coalesce((p->>'no_checker_today')::boolean, false));
  return app.mutation_done(p, 'aw_submit_count', r);
end $$;

-- ---------- Component 1: monthly DHIS2 figures (counter) ----------
create or replace function public.aw_enter_dhis2(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles; seen jsonb; cr public.corners; m date := date_trunc('month', (p->>'month')::date)::date; chk jsonb;
begin
  seen := app.mutation_seen(p); if seen is not null then return seen; end if;
  me := app.require(array['counter','uhfpo']::public.app_role[]);
  select * into cr from public.corners where id = (p->>'corner_id')::uuid;
  if not found or (me.role = 'counter' and cr.id is distinct from me.corner_id) or (me.role = 'uhfpo' and cr.upazila_id is distinct from me.upazila_id) then
    raise exception 'AW_FORBIDDEN: not your corner';
  end if;
  if m >= date_trunc('month', app.today())::date then raise exception 'AW_INVALID: only a month that has ended can be entered'; end if;
  insert into public.monthly_dhis2(corner_id, month, upazila_id, district_id, pneumonia, cough_cold, entered_by)
  values (cr.id, m, cr.upazila_id, cr.district_id, (p->>'pneumonia')::int, (p->>'cough_cold')::int, me.user_id)
  on conflict (corner_id, month) do update set pneumonia = excluded.pneumonia, cough_cold = excluded.cough_cold, entered_by = excluded.entered_by;
  chk := app.pneumonia_check(cr.id, m);
  if coalesce((chk->>'alarm')::boolean, false) then
    perform app.add_task(cr.id, 'pneumonia_share', 'pneumonia', null, null, m, app.today() + 7, 'pneu:' || cr.id || ':' || m);
  end if;
  return app.mutation_done(p, 'aw_enter_dhis2', jsonb_build_object('status','ok') || coalesce(chk, '{}'::jsonb));
end $$;

-- ---------- Component 1: weekly double check (checker) ----------
create or replace function public.aw_submit_check(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles; seen jsonb; c public.counts; chk_id uuid := (p->>'id')::uuid; n_exp int; n_got int; v_match int; v_diff int; v_out text; r jsonb;
begin
  seen := app.mutation_seen(p); if seen is not null then return seen; end if;
  me := app.require(array['checker']::public.app_role[]);
  select * into c from public.counts where id = (p->>'count_id')::uuid;
  if not found or c.corner_id is distinct from me.corner_id then raise exception 'AW_FORBIDDEN: not your corner'; end if;
  if c.counter_id = me.user_id then raise exception 'AW_FORBIDDEN: the counter cannot double-check her own count'; end if;
  if exists (select 1 from public.checks where id = chk_id) then
    return app.mutation_done(p, 'aw_submit_check', jsonb_build_object('status','ok','check_id',chk_id));
  end if;
  if exists (select 1 from public.checks where count_id = c.id) then
    return app.conflict(p, 'aw_submit_check', 'already_checked', c.corner_id, c.upazila_id);
  end if;
  select count(*) into n_exp from public.picks where count_id = c.id and assigned_to = 'checker';
  select count(distinct pk.id) into n_got from jsonb_array_elements(p->'answers') a join public.picks pk
    on pk.id = (a->>'pick_id')::uuid and pk.count_id = c.id and pk.assigned_to = 'checker';
  if n_got <> n_exp or jsonb_array_length(p->'answers') <> n_exp then raise exception 'AW_INVALID: answer each assigned child once'; end if;

  insert into public.checks(id, count_id, corner_id, upazila_id, district_id, week_start, checker_id, matches, differs, outcome)
  values (chk_id, c.id, c.corner_id, c.upazila_id, c.district_id, c.week_start, me.user_id, 0, 0, 'stands');
  insert into public.check_answers(check_id, pick_id, corner_id, upazila_id, district_id, week_start, ref, illness, medicine, counter_illness, counter_medicine, match)
  select chk_id, pk.id, c.corner_id, c.upazila_id, c.district_id, c.week_start, pk.ref, (a->>'illness')::public.check_illness,
         coalesce((a->>'medicine')::public.medicine, 'none'), r.illness, r.medicine,
         (a->>'illness') = r.illness::text and ((a->>'illness') = 'other' or (a->>'medicine') = r.medicine::text)
  from jsonb_array_elements(p->'answers') a join public.picks pk on pk.id = (a->>'pick_id')::uuid join public.count_rows r on r.id = pk.row_id;
  select count(*) filter (where match), count(*) filter (where not match) into v_match, v_diff from public.check_answers where check_id = chk_id;
  v_out := case when v_diff <= 1 then 'stands' else 'needs_review' end;   -- 4 or 5 of 5 match: the week stands
  update public.checks set matches = v_match, differs = v_diff, outcome = v_out where id = chk_id;
  update public.counts set check_status = v_out where id = c.id;
  if v_out = 'stands' and c.released_at is null then perform app.release(c.id);
  elsif c.released_at is not null then perform app.recompute_from(c.corner_id, c.week_start); end if;
  r := jsonb_build_object('status','ok','check_id',chk_id,'matches',v_match,'differs',v_diff,'outcome',v_out);
  return app.mutation_done(p, 'aw_submit_check', r);
end $$;

-- Two people agree the right entry from the register for a child where the answers differed
create or replace function public.aw_resolve_difference(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles; seen jsonb; a public.check_answers; pk public.picks; c public.counts; left_open int;
begin
  seen := app.mutation_seen(p); if seen is not null then return seen; end if;
  me := app.require(array['counter','checker','uhfpo']::public.app_role[]);
  select * into a from public.check_answers where id = (p->>'answer_id')::uuid;
  if not found then raise exception 'AW_INVALID: no such answer'; end if;
  if (me.role in ('counter','checker') and a.corner_id is distinct from me.corner_id) or (me.role = 'uhfpo' and a.upazila_id is distinct from me.upazila_id) then
    raise exception 'AW_FORBIDDEN: not your corner';
  end if;
  if a.match then raise exception 'AW_INVALID: these answers already match'; end if;
  if a.resolved then return app.mutation_done(p, 'aw_resolve_difference', jsonb_build_object('status','ok','already',true)); end if;
  select * into pk from public.picks where id = a.pick_id;
  select * into c from public.counts where id = pk.count_id;
  perform app.correct_row(pk.row_id, (p->>'final_illness')::public.check_illness, coalesce((p->>'final_medicine')::public.medicine, 'none'));
  update public.check_answers set resolved = true, final_illness = (p->>'final_illness')::public.check_illness,
    final_medicine = coalesce((p->>'final_medicine')::public.medicine, 'none'), resolved_by = me.user_id, resolved_at = now() where id = a.id;
  select count(*) into left_open from public.check_answers ca join public.checks ch on ch.id = ca.check_id
    where ch.count_id = c.id and not ca.match and not ca.resolved;
  if c.check_status = 'needs_review' and left_open = 0 then
    update public.counts set check_status = 'resolved' where id = c.id;
  end if;
  if c.released_at is null and left_open = 0 then perform app.release(c.id);
  elsif c.released_at is not null then perform app.recompute_from(c.corner_id, c.week_start); end if;
  return app.mutation_done(p, 'aw_resolve_difference', jsonb_build_object('status','ok','left_open',left_open));
end $$;

-- ---------- Component 2: tasks, visits, cards ----------
create or replace function public.aw_assign_task(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles; seen jsonb; t public.tasks; who public.profiles;
begin
  seen := app.mutation_seen(p); if seen is not null then return seen; end if;
  me := app.require(array['uhfpo']::public.app_role[]);
  select * into t from public.tasks where id = (p->>'task_id')::uuid;
  if not found or t.upazila_id is distinct from me.upazila_id then raise exception 'AW_FORBIDDEN: not your upazila'; end if;
  if t.status <> 'open' then raise exception 'AW_INVALID: task is already closed'; end if;
  select * into who from public.profiles where user_id = (p->>'assignee_id')::uuid and active;
  if not found or who.role not in ('uhfpo','supervisor') or who.upazila_id is distinct from me.upazila_id then
    raise exception 'AW_INVALID: assign the UH&FPO or a supervisor of this upazila';
  end if;
  update public.tasks set assigned_to = who.user_id, assigned_by = me.user_id, assigned_at = now() where id = t.id;
  return app.mutation_done(p, 'aw_assign_task', jsonb_build_object('status','ok'));
end $$;

create or replace function public.aw_save_visit(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles; seen jsonb; t public.tasks; vid uuid := (p->>'id')::uuid; vdate date := (p->>'visit_date')::date;
  rc public.counts; v_pm int := 0; v_pt int := 0; v_rm int := 0; v_rt int := 0; recount jsonb := '[]'::jsonb; parents jsonb := '[]'::jsonb;
  e jsonb; row_ public.count_rows; pk public.picks; m boolean; v_res public.visit_result := (p->>'result')::public.visit_result; fl public.flags; on_t boolean;
  earliest date;
begin
  seen := app.mutation_seen(p); if seen is not null then return seen; end if;
  me := app.require(array['uhfpo','supervisor']::public.app_role[]);
  select * into t from public.tasks where id = (p->>'task_id')::uuid;
  if not found or t.upazila_id is distinct from me.upazila_id or (me.role = 'supervisor' and t.assigned_to is distinct from me.user_id) then
    raise exception 'AW_FORBIDDEN: this visit is not assigned to you';
  end if;
  if exists (select 1 from public.visits where id = vid) then return app.mutation_done(p, 'aw_save_visit', jsonb_build_object('status','ok','visit_id',vid)); end if;
  if t.status <> 'open' then return app.conflict(p, 'aw_save_visit', 'task_already_closed', t.corner_id, t.upazila_id); end if;
  earliest := coalesce(t.week_start + 7, t.month, t.due_date - 31);
  if vdate is null or vdate > app.today() or vdate < earliest then raise exception 'AW_INVALID: visit date must be between % and today', earliest; end if;

  -- parent check: packet and ticket compared with the register entry
  for e in select * from jsonb_array_elements(coalesce(p->'parent_checks','[]'::jsonb)) limit 5 loop
    m := (e->>'illness') = (e->>'register_illness') and (e->>'medicine') = (e->>'register_medicine');
    v_pt := v_pt + 1; if m then v_pm := v_pm + 1; end if;
    parents := parents || jsonb_build_object('illness', e->>'illness', 'medicine', e->>'medicine', 'ref', left(e->>'ref', 40),
      'register_illness', e->>'register_illness', 'register_medicine', e->>'register_medicine', 'match', m);
  end loop;

  -- recount: the hidden picks from the latest count before the visit
  select * into rc from public.counts where corner_id = t.corner_id and released_at is not null and week_start + 7 <= vdate
    order by week_start desc limit 1;
  for e in select * from jsonb_array_elements(coalesce(p->'recount','[]'::jsonb)) loop
    select * into pk from public.picks where id = (e->>'pick_id')::uuid and count_id = rc.id and assigned_to = 'supervisor';
    if not found then raise exception 'AW_INVALID: recount must use the hidden serial numbers of the latest count'; end if;
    select * into row_ from public.count_rows where id = pk.row_id;
    m := (e->>'illness') = row_.illness::text and ((e->>'illness') = 'other' or (e->>'medicine') = row_.medicine::text);
    v_rt := v_rt + 1; if m then v_rm := v_rm + 1; end if;
    recount := recount || jsonb_build_object('pick_id', pk.id, 'ref', pk.ref, 'illness', e->>'illness', 'medicine', e->>'medicine',
      'counter_illness', row_.illness, 'counter_medicine', row_.medicine, 'match', m);
  end loop;

  on_t := vdate <= t.due_date;
  insert into public.visits(id, task_id, corner_id, upazila_id, district_id, visit_date, visitor_id, recount_week, parent_checks, parent_matches, parent_total,
    recount, recount_matches, recount_total, syrup_check, result, reason, action_text, on_time)
  values (vid, t.id, t.corner_id, t.upazila_id, t.district_id, vdate, me.user_id, rc.week_start, parents, v_pm, v_pt, recount, v_rm, v_rt,
    p->'syrup_check', v_res, nullif(p->>'reason','')::public.visit_reason, left(p->>'action_text', 600), on_t);
  update public.tasks set status = 'done', done_visit_id = vid, done_at = now(), on_time = on_t where id = t.id;

  if t.flag_id is not null then
    select * into fl from public.flags where id = t.flag_id;
    if v_res = 'real_prescribing' then update public.flags set confirmed = true where id = fl.id; end if;
    if t.kind = 'ready_to_close' and v_res <> 'wrong_data' then
      update public.flags set status = 'closed', closed_at = now(), closed_visit_id = vid where id = fl.id and status = 'open';
    end if;
  end if;
  if t.kind = 'blanks' then
    update public.flags set status = 'closed', closed_at = now(), closed_visit_id = vid where corner_id = t.corner_id and kind = 'recording' and status = 'open';
  end if;
  -- wrong data found: the supervisor's recount answers replace the counter's, and the weeks are worked out again
  if v_res = 'wrong_data' and rc.id is not null then
    for e in select * from jsonb_array_elements(recount) loop
      if not (e->>'match')::boolean then
        select * into pk from public.picks where id = (e->>'pick_id')::uuid;
        perform app.correct_row(pk.row_id, (e->>'illness')::public.check_illness, coalesce((e->>'medicine')::public.medicine, 'none'));
      end if;
    end loop;
    perform app.recompute_from(t.corner_id, rc.week_start);
  end if;
  return app.mutation_done(p, 'aw_save_visit', jsonb_build_object('status','ok','visit_id',vid,'on_time',on_t,
    'parent_matches',v_pm,'parent_total',v_pt,'recount_matches',v_rm,'recount_total',v_rt));
end $$;

create or replace function public.aw_send_card(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles; seen jsonb; k public.cards;
begin
  seen := app.mutation_seen(p); if seen is not null then return seen; end if;
  me := app.require(array['uhfpo']::public.app_role[]);
  select * into k from public.cards where id = (p->>'card_id')::uuid;
  if not found or k.upazila_id is distinct from me.upazila_id then raise exception 'AW_FORBIDDEN: not your upazila'; end if;
  update public.cards set status = 'sent', sent_at = coalesce(sent_at, now()), sent_by = me.user_id where id = k.id;
  update public.messages set status = 'sent', sent_at = coalesce(sent_at, now()), sent_by = me.user_id
    where corner_id = k.corner_id and week_start = k.week_start and audience = 'corner';
  return app.mutation_done(p, 'aw_send_card', jsonb_build_object('status','ok'));
end $$;

create or replace function public.aw_acknowledge(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles; seen jsonb; v_corner uuid; v_upazila uuid; v_ver int; v_status text; v_aud text;
begin
  seen := app.mutation_seen(p); if seen is not null then return seen; end if;
  me := app.require(array['corner_provider','uhfpo']::public.app_role[]);
  if p->>'item_type' = 'card' then
    select corner_id, upazila_id, version, status, 'corner' into v_corner, v_upazila, v_ver, v_status, v_aud from public.cards where id = (p->>'item_id')::uuid;
  else
    select corner_id, upazila_id, version, status, audience into v_corner, v_upazila, v_ver, v_status, v_aud from public.messages where id = (p->>'item_id')::uuid;
  end if;
  if v_corner is null then raise exception 'AW_INVALID: no such item'; end if;
  if me.role = 'corner_provider' and (v_corner is distinct from me.corner_id or v_status <> 'sent' or v_aud <> 'corner') then raise exception 'AW_FORBIDDEN: not sent to you'; end if;
  if me.role = 'uhfpo' and v_upazila is distinct from me.upazila_id then raise exception 'AW_FORBIDDEN: not your upazila'; end if;
  insert into public.receipts(item_type, item_id, item_version, user_id, corner_id, upazila_id)
  values (p->>'item_type', (p->>'item_id')::uuid, v_ver, me.user_id, v_corner, v_upazila)
  on conflict (item_type, item_id, user_id) do update set item_version = excluded.item_version, received_at = now();
  return app.mutation_done(p, 'aw_acknowledge', jsonb_build_object('status','ok'));
end $$;

-- ---------- Admin: places, accounts, baseline, settings ----------
create or replace function public.aw_admin_save_place(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles; seen jsonb; v_id uuid := coalesce(nullif(p->>'id','')::uuid, gen_random_uuid()); u public.upazilas; f public.facilities;
begin
  seen := app.mutation_seen(p); if seen is not null then return seen; end if;
  me := app.require(array['admin']::public.app_role[]);
  if p->>'kind' = 'upazila' then
    insert into public.upazilas(id, district_id, name_en, name_bn) values (v_id, me.district_id, p->>'name_en', p->>'name_bn')
    on conflict (id) do update set name_en = excluded.name_en, name_bn = excluded.name_bn where upazilas.district_id = me.district_id;
  elsif p->>'kind' = 'facility' then
    select * into u from public.upazilas where id = (p->>'upazila_id')::uuid and district_id = me.district_id;
    if not found then raise exception 'AW_FORBIDDEN: upazila not in your district'; end if;
    insert into public.facilities(id, upazila_id, district_id, name_en, name_bn, kind) values (v_id, u.id, me.district_id, p->>'name_en', p->>'name_bn', coalesce(p->>'facility_kind','UHC'))
    on conflict (id) do update set name_en = excluded.name_en, name_bn = excluded.name_bn, kind = excluded.kind where facilities.district_id = me.district_id;
  elsif p->>'kind' = 'corner' then
    select * into f from public.facilities where id = (p->>'facility_id')::uuid and district_id = me.district_id;
    if not found then raise exception 'AW_FORBIDDEN: facility not in your district'; end if;
    insert into public.corners(id, facility_id, upazila_id, district_id, name_en, name_bn, has_serials, active)
    values (v_id, f.id, f.upazila_id, me.district_id, p->>'name_en', p->>'name_bn', coalesce((p->>'has_serials')::boolean, true), coalesce((p->>'active')::boolean, true))
    on conflict (id) do update set name_en = excluded.name_en, name_bn = excluded.name_bn, has_serials = excluded.has_serials, active = excluded.active
    where corners.district_id = me.district_id;
  else raise exception 'AW_INVALID: kind must be upazila, facility or corner'; end if;
  return app.mutation_done(p, 'aw_admin_save_place', jsonb_build_object('status','ok','id',v_id));
end $$;

create or replace function public.aw_admin_invite(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles; seen jsonb; r public.app_role := (p->>'role')::public.app_role; em text := lower(trim(p->>'email'));
  cr public.corners; v_up uuid; v_corner uuid;
begin
  seen := app.mutation_seen(p); if seen is not null then return seen; end if;
  me := app.require(array['admin']::public.app_role[]);
  if em !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then raise exception 'AW_INVALID: email address looks wrong'; end if;
  if r in ('counter','checker','corner_provider') then
    select * into cr from public.corners where id = (p->>'corner_id')::uuid and district_id = me.district_id;
    if not found then raise exception 'AW_INVALID: choose a corner in your district'; end if;
    v_corner := cr.id; v_up := cr.upazila_id;
  elsif r in ('uhfpo','supervisor') then
    select id into v_up from public.upazilas where id = (p->>'upazila_id')::uuid and district_id = me.district_id;
    if v_up is null then raise exception 'AW_INVALID: choose an upazila in your district'; end if;
  end if;
  insert into public.invitations(email, full_name, role, district_id, upazila_id, corner_id, invited_by)
  values (em, left(p->>'full_name', 120), r, me.district_id, v_up, v_corner, me.user_id)
  on conflict (email) do update set full_name = excluded.full_name, role = excluded.role, upazila_id = excluded.upazila_id,
    corner_id = excluded.corner_id, invited_by = excluded.invited_by
  where invitations.district_id = me.district_id;
  -- if the person already has an account, change the role straight away
  update public.profiles set role = r, upazila_id = v_up, corner_id = v_corner, full_name = coalesce(left(p->>'full_name', 120), full_name)
  where email = em and district_id = me.district_id;
  -- if the person created an account before being invited, give that account its role now
  insert into public.profiles(user_id, email, full_name, role, district_id, upazila_id, corner_id)
  select u.id, em, left(p->>'full_name', 120), r, me.district_id, v_up, v_corner from auth.users u where lower(u.email) = em
  on conflict (user_id) do nothing;
  update public.invitations set used_at = now() where email = em and used_at is null
    and exists (select 1 from public.profiles where email = em);
  return app.mutation_done(p, 'aw_admin_invite', jsonb_build_object('status','ok'));
end $$;

create or replace function public.aw_admin_set_active(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles; seen jsonb;
begin
  seen := app.mutation_seen(p); if seen is not null then return seen; end if;
  me := app.require(array['admin']::public.app_role[]);
  if (p->>'user_id')::uuid = me.user_id then raise exception 'AW_INVALID: you cannot switch off your own account'; end if;
  update public.profiles set active = (p->>'active')::boolean where user_id = (p->>'user_id')::uuid and district_id = me.district_id;
  return app.mutation_done(p, 'aw_admin_set_active', jsonb_build_object('status','ok'));
end $$;

-- Lock the district average from the first baseline weeks; the red line exists only after this.
create or replace function public.aw_admin_lock_baseline(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles; seen jsonb; d public.districts; weeks date[]; i public.illness; v_x int; v_n int; v_p numeric; cr record;
begin
  seen := app.mutation_seen(p); if seen is not null then return seen; end if;
  me := app.require(array['admin']::public.app_role[]);
  select * into d from public.districts where id = me.district_id;
  select array_agg(w order by w) into weeks from (select distinct week_start w from public.counts
     where district_id = d.id and released_at is not null and (d.pilot_start is null or week_start >= d.pilot_start) order by 1 limit d.baseline_weeks) s;
  if coalesce(array_length(weeks, 1), 0) < d.baseline_weeks then
    raise exception 'AW_INVALID: % weeks counted so far; % are needed before the district average can be set', coalesce(array_length(weeks, 1), 0), d.baseline_weeks;
  end if;
  foreach i in array array['cough_cold','diarrhoea']::public.illness[] loop
    select count(*) filter (where app.is_abx(r.medicine)), count(*) into v_x, v_n
    from public.count_rows r join public.counts c on c.id = r.count_id
    where c.district_id = d.id and c.week_start = any(weeks) and c.released_at is not null and r.illness = i and not r.excluded;
    v_p := coalesce(nullif(p->'override'->>i::text, '')::numeric, v_x::numeric / nullif(v_n, 0));
    if v_p is null then raise exception 'AW_INVALID: no children counted for %', i; end if;
    insert into public.baselines(district_id, illness, p, x, n, weeks, first_week, last_week, locked_by)
    values (d.id, i, v_p, v_x, v_n, d.baseline_weeks, weeks[1], weeks[array_length(weeks, 1)], me.user_id)
    on conflict (district_id, illness) do update set p = excluded.p, x = excluded.x, n = excluded.n, weeks = excluded.weeks,
      first_week = excluded.first_week, last_week = excluded.last_week, locked_at = now(), locked_by = excluded.locked_by;
  end loop;
  for cr in select id from public.corners where district_id = d.id loop
    perform app.recompute_from(cr.id, weeks[1]);
  end loop;
  return app.mutation_done(p, 'aw_admin_lock_baseline', jsonb_build_object('status','ok','first_week',weeks[1],'last_week',weeks[array_length(weeks,1)]));
end $$;

create or replace function public.aw_admin_settings(p jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare me public.profiles; seen jsonb; allowed text[] := array['syrup_drop_ratio','syrup_stable_ratio','syrup_min_prop','blank_alarm','offline_days','auto_send_cards','allow_current_week'];
  s jsonb := '{}'::jsonb; k text;
begin
  seen := app.mutation_seen(p); if seen is not null then return seen; end if;
  me := app.require(array['admin']::public.app_role[]);
  for k in select jsonb_object_keys(coalesce(p->'settings','{}'::jsonb)) loop
    if k = any(allowed) then s := s || jsonb_build_object(k, p->'settings'->k); end if;
  end loop;
  update public.districts set settings = settings || s, pilot_start = coalesce(nullif(p->>'pilot_start','')::date, pilot_start) where id = me.district_id;
  return app.mutation_done(p, 'aw_admin_settings', jsonb_build_object('status','ok'));
end $$;

-- ---------- Component 3: monthly summary ----------
create or replace function public.aw_monthly_summary(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare me public.profiles := app.me(); first_m date; res jsonb;
begin
  if me.user_id is null or me.role not in ('uhfpo','civil_surgeon') then return '[]'::jsonb; end if;
  select date_trunc('month', min(week_start + 7))::date into first_m from public.counts where district_id = me.district_id;
  if first_m is null then return '[]'::jsonb; end if;
  with months as (
    select g::date m from generate_series(first_m, date_trunc('month', app.today())::date, interval '1 month') g
  ), cs as (
    select * from public.corners where district_id = me.district_id and (me.role = 'civil_surgeon' or upazila_id = me.upazila_id)
  )
  select coalesce(jsonb_agg(to_jsonb(s) order by s.month, s.corner_id), '[]'::jsonb) into res from (
    select cs.id corner_id, cs.upazila_id, m.m as month,
      (select count(*) from public.tasks t where t.corner_id = cs.id and t.status <> 'cancelled' and date_trunc('month', t.due_date) = m.m) visits_due,
      (select count(*) from public.tasks t where t.corner_id = cs.id and t.status = 'done' and t.on_time and date_trunc('month', t.due_date) = m.m) visits_on_time,
      (select count(*) from public.tasks t where t.corner_id = cs.id and t.status = 'open' and t.due_date < app.today() and date_trunc('month', t.due_date) = m.m) overdue,
      (select case when bool_or(t.status = 'done') then true when bool_or(t.status = 'open' and t.due_date >= app.today()) then null else false end
         from public.tasks t where t.corner_id = cs.id and t.kind = 'monthly_visit' and t.month = m.m) unannounced_done,
      (select coalesce(sum(v.parent_matches), 0) from public.visits v where v.corner_id = cs.id and date_trunc('month', v.visit_date) = m.m) parent_matches,
      (select coalesce(sum(v.parent_total), 0) from public.visits v where v.corner_id = cs.id and date_trunc('month', v.visit_date) = m.m) parent_total,
      (select coalesce(sum(v.recount_matches), 0) from public.visits v where v.corner_id = cs.id and date_trunc('month', v.visit_date) = m.m) recount_matches,
      (select coalesce(sum(v.recount_total), 0) from public.visits v where v.corner_id = cs.id and date_trunc('month', v.visit_date) = m.m) recount_total,
      (select coalesce(sum(ch.matches), 0) from public.checks ch where ch.corner_id = cs.id and date_trunc('month', ch.week_start + 7) = m.m) dc_matches,
      (select coalesce(sum(ch.matches + ch.differs), 0) from public.checks ch where ch.corner_id = cs.id and date_trunc('month', ch.week_start + 7) = m.m) dc_total,
      (select count(*) from public.flags f where f.corner_id = cs.id and f.kind = 'prescribing' and date_trunc('month', f.opened_week + 7) = m.m) flags_opened,
      (select count(*) from public.flags f where f.corner_id = cs.id and f.kind = 'prescribing' and date_trunc('month', f.closed_at at time zone 'Asia/Dhaka') = m.m) flags_closed,
      (select count(*) from public.visits v join public.tasks t on t.id = v.task_id where v.corner_id = cs.id and t.flag_id is not null
         and v.result = 'real_prescribing' and date_trunc('month', v.visit_date) = m.m) flags_confirmed,
      (select count(*) from public.visits v where v.corner_id = cs.id and v.result = 'wrong_data' and date_trunc('month', v.visit_date) = m.m) wrong_data,
      (select count(*) from public.visits v where v.corner_id = cs.id and v.result = 'wrong_data' and v.visit_date < (m.m + interval '1 month')) wrong_data_to_date,
      app.pneumonia_check(cs.id, (m.m - interval '1 month')::date) pneumonia_prev_month,
      (select coalesce(sum(q.abx_access), 0) from public.weekly_quality q where q.corner_id = cs.id and date_trunc('month', q.week_start + 7) = m.m) abx_access,
      (select coalesce(sum(q.abx_total), 0) from public.weekly_quality q where q.corner_id = cs.id and date_trunc('month', q.week_start + 7) = m.m) abx_total,
      (select coalesce(sum(q.not_written), 0) from public.weekly_quality q where q.corner_id = cs.id and date_trunc('month', q.week_start + 7) = m.m) not_written,
      (select coalesce(sum(q.n_counted), 0) from public.weekly_quality q where q.corner_id = cs.id and date_trunc('month', q.week_start + 7) = m.m) n_counted
    from cs cross join months m
  ) s;
  return res;
end $$;

-- ---------- sync: everything the caller may see that changed since the last pull ----------
-- security invoker: the row rules (RLS) decide what comes back.
create or replace function public.aw_pull(p jsonb default '{}'::jsonb) returns jsonb
language plpgsql security invoker set search_path = public as $$
declare since timestamptz := coalesce(nullif(p->>'since','')::timestamptz, '-infinity'::timestamptz); r jsonb := '{}'::jsonb; t text; v jsonb;
begin
  if auth.uid() is null then raise exception 'AW_AUTH: not signed in'; end if;
  if since <> '-infinity'::timestamptz then since := since - interval '2 minutes'; end if;
  foreach t in array array['districts','upazilas','facilities','corners','profiles','invitations','baselines','counts','count_rows','picks','checks',
    'check_answers','indicators','weekly_quality','flags','tasks','visits','messages','cards','receipts','monthly_dhis2','sync_conflicts'] loop
    execute format('select coalesce(jsonb_agg(to_jsonb(aw_row)), ''[]''::jsonb) from public.%I aw_row where aw_row.updated_at > $1', t) into v using since;
    r := r || jsonb_build_object(t, v);
  end loop;
  return r || jsonb_build_object('server_time', now(), 'today', app.today(), 'me', to_jsonb(app.me()),
                                 'summary', public.aw_monthly_summary('{}'::jsonb), 'full', since = '-infinity'::timestamptz);
end $$;
