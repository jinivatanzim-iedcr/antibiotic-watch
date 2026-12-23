-- Antibiotic Watch: who may read what (row level security) and grants.
-- Writes happen only through the aw_* functions; no role can insert, update or delete a table directly.

do $$ declare t text; begin
  foreach t in array array['districts','upazilas','facilities','corners','profiles','invitations','baselines','counts','count_rows','picks','checks',
    'check_answers','indicators','weekly_quality','flags','tasks','visits','messages','cards','receipts','monthly_dhis2','mutation_log','sync_conflicts','audit_log'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;
revoke all on public.mutation_log from authenticated;

-- helper functions used inside the rules
revoke all on all functions in schema app from public;
grant usage on schema app to authenticated;
grant execute on function app.role(), app.corner(), app.upazila(), app.district(), app.me(), app.today() to authenticated;

-- drop old versions so the file can be re-run
do $$ declare r record; begin
  for r in select policyname, tablename from pg_policies where schemaname = 'public' and policyname like 'aw_%' loop
    execute format('drop policy %I on public.%I', r.policyname, r.tablename);
  end loop;
end $$;

-- places: everyone sees the places in their own area
create policy aw_read on public.districts for select to authenticated using (id = (select app.district()));
create policy aw_read on public.upazilas for select to authenticated using (
  district_id = (select app.district()) and ((select app.role()) in ('civil_surgeon','admin') or id = (select app.upazila())));
create policy aw_read on public.facilities for select to authenticated using (
  district_id = (select app.district()) and ((select app.role()) in ('civil_surgeon','admin') or upazila_id = (select app.upazila())));
create policy aw_read on public.corners for select to authenticated using (
  district_id = (select app.district()) and (
    (select app.role()) in ('civil_surgeon','admin')
    or ((select app.role()) in ('uhfpo','supervisor') and upazila_id = (select app.upazila()))
    or id = (select app.corner())));

create policy aw_read on public.profiles for select to authenticated using (
  user_id = auth.uid()
  or ((select app.role()) = 'uhfpo' and upazila_id = (select app.upazila()))
  or ((select app.role()) = 'admin' and district_id = (select app.district())));
create policy aw_read on public.invitations for select to authenticated using (
  (select app.role()) = 'admin' and district_id = (select app.district()));
create policy aw_read on public.baselines for select to authenticated using (district_id = (select app.district()));

-- Component 1 data. The counter never sees how the picks were split; the checker never sees the counter's answers before she submits.
create policy aw_read on public.counts for select to authenticated using (
  ((select app.role()) in ('counter','checker') and corner_id = (select app.corner()))
  or ((select app.role()) in ('uhfpo','supervisor') and upazila_id = (select app.upazila())));
-- the supervisor recounts blind, like the checker: he never reads the counter's answers
create policy aw_read on public.count_rows for select to authenticated using (
  ((select app.role()) = 'counter' and corner_id = (select app.corner()))
  or ((select app.role()) = 'uhfpo' and upazila_id = (select app.upazila())));
create policy aw_read on public.picks for select to authenticated using (
  ((select app.role()) = 'checker' and corner_id = (select app.corner()) and assigned_to = 'checker')
  or ((select app.role()) = 'supervisor' and upazila_id = (select app.upazila()) and assigned_to = 'supervisor')
  or ((select app.role()) = 'uhfpo' and upazila_id = (select app.upazila())));
create policy aw_read on public.checks for select to authenticated using (
  ((select app.role()) in ('checker','counter') and corner_id = (select app.corner()))
  or ((select app.role()) = 'uhfpo' and upazila_id = (select app.upazila())));
create policy aw_read on public.check_answers for select to authenticated using (
  ((select app.role()) = 'checker' and corner_id = (select app.corner()))
  or ((select app.role()) = 'counter' and corner_id = (select app.corner()) and not match)
  or ((select app.role()) = 'uhfpo' and upazila_id = (select app.upazila())));
create policy aw_read on public.monthly_dhis2 for select to authenticated using (
  ((select app.role()) = 'counter' and corner_id = (select app.corner()))
  or ((select app.role()) = 'uhfpo' and upazila_id = (select app.upazila())));

-- results: Component 3 for the UH&FPO (own upazila) and the civil surgeon (whole district)
create policy aw_read on public.indicators for select to authenticated using (
  ((select app.role()) = 'counter' and corner_id = (select app.corner()))
  or ((select app.role()) in ('uhfpo','supervisor') and upazila_id = (select app.upazila()))
  or ((select app.role()) = 'civil_surgeon' and district_id = (select app.district())));
create policy aw_read on public.weekly_quality for select to authenticated using (
  ((select app.role()) = 'counter' and corner_id = (select app.corner()))
  or ((select app.role()) in ('uhfpo','supervisor') and upazila_id = (select app.upazila()))
  or ((select app.role()) = 'civil_surgeon' and district_id = (select app.district())));
create policy aw_read on public.flags for select to authenticated using (
  ((select app.role()) = 'counter' and corner_id = (select app.corner()))
  or ((select app.role()) in ('uhfpo','supervisor') and upazila_id = (select app.upazila()))
  or ((select app.role()) = 'civil_surgeon' and district_id = (select app.district())));
-- the date of the unannounced monthly visit is shown only to the UH&FPO and the person he sends
create policy aw_read on public.tasks for select to authenticated using (
  ((select app.role()) = 'uhfpo' and upazila_id = (select app.upazila()))
  or ((select app.role()) = 'supervisor' and assigned_to = auth.uid())
  or ((select app.role()) = 'civil_surgeon' and district_id = (select app.district())
      and not (kind = 'monthly_visit' and status = 'open' and due_date >= (select app.today()))));
create policy aw_read on public.visits for select to authenticated using (
  ((select app.role()) = 'uhfpo' and upazila_id = (select app.upazila()))
  or ((select app.role()) = 'supervisor' and visitor_id = auth.uid()));

-- Component 2: messages and cards
create policy aw_read on public.messages for select to authenticated using (
  ((select app.role()) = 'uhfpo' and upazila_id = (select app.upazila()))
  or ((select app.role()) = 'corner_provider' and corner_id = (select app.corner()) and audience = 'corner' and status = 'sent'));
create policy aw_read on public.cards for select to authenticated using (
  ((select app.role()) = 'uhfpo' and upazila_id = (select app.upazila()))
  or ((select app.role()) = 'counter' and corner_id = (select app.corner()))
  or ((select app.role()) = 'corner_provider' and corner_id = (select app.corner()) and status = 'sent'));
create policy aw_read on public.receipts for select to authenticated using (
  user_id = auth.uid() or ((select app.role()) = 'uhfpo' and upazila_id = (select app.upazila())));

create policy aw_read on public.sync_conflicts for select to authenticated using (
  user_id = auth.uid() or ((select app.role()) = 'uhfpo' and upazila_id = (select app.upazila())));
create policy aw_read on public.audit_log for select to authenticated using (
  (select app.role()) = 'uhfpo' and upazila_id = (select app.upazila()));

-- API functions: signed-in users only (each one checks the role itself)
do $$ declare f text; begin
  foreach f in array array['aw_submit_count','aw_enter_dhis2','aw_submit_check','aw_resolve_difference','aw_assign_task','aw_save_visit',
    'aw_send_card','aw_acknowledge','aw_admin_save_place','aw_admin_invite','aw_admin_set_active','aw_admin_lock_baseline','aw_admin_settings',
    'aw_monthly_summary','aw_pull'] loop
    execute format('revoke all on function public.%I(jsonb) from public, anon', f);
    execute format('grant execute on function public.%I(jsonb) to authenticated', f);
  end loop;
end $$;
