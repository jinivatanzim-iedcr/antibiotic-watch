-- Run ONCE in the Supabase SQL editor, after the four files in supabase/migrations/.
-- It creates your real district and invites the first Admin. Change the three values marked CHANGE.
-- Then the Admin opens the app, taps "Create account" with this email, and sets up upazilas, corners and people in the app.
do $$
declare d uuid;
begin
  insert into public.districts(name_en, name_bn, pilot_start, settings)
  values ('Pilot district',                -- CHANGE: district name in English
          'পাইলট জেলা',                    -- CHANGE: district name in Bangla
          null,                             -- the Admin sets the pilot's first Saturday later, in Set-up > Settings
          '{"allow_current_week": false, "auto_send_cards": false, "offline_days": 14}'::jsonb)
  returning id into d;
  insert into public.invitations(email, full_name, role, district_id)
  values (lower('admin@example.org'),       -- CHANGE: the first Admin's email
          'District admin', 'admin', d);
end $$;

-- Check:
select d.name_en, i.email, i.role from public.districts d join public.invitations i on i.district_id = d.id;
