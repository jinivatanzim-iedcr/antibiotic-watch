-- usage: psql -v email=... -f pull_as.sql
begin;
select set_config('request.jwt.claims', json_build_object('sub',(select id from auth.users where email=:'email'))::text, true);
set local role authenticated;
select :'email' as who, (select string_agg(k||'='||jsonb_array_length(v), ' ' order by k) from jsonb_each(public.aw_pull('{}')) e(k,v) where jsonb_typeof(v)='array') tables;
rollback;
