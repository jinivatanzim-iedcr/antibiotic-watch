# Running the tests

All tests use invented data. Run them on a test database, never on the real one.

```
# 1. a local PostgreSQL 15+ with the schema and the demo district
createdb aw
psql -d aw -f dev/auth_shim.sql
for f in supabase/migrations/*.sql; do psql -d aw -f $f; done
psql -d aw -f supabase/demo/demo_seed.sql -c "select demo.seed()"

# 2. database tests (53 checks; everything is rolled back)
psql -d aw -f tests/sql/test_all.sql

# 3. phone formula tests
cd app && npm test

# 4. browser tests (needs Python Playwright)
cd app && npx vite build --mode demo && npx vite preview --port 4173 &      # demo build
node dev/rest-shim.mjs &                                                     # local stand-in for Supabase
cd app && VITE_SUPABASE_URL=http://localhost:54321 VITE_SUPABASE_ANON_KEY=x npx vite build --outDir dist-live && npx vite preview --outDir dist-live --port 4174 &
python3 tests/e2e/flow_demo.py   # all roles, one browser (20 checks)
python3 tests/e2e/flow_live.py   # two phones, offline, conflicts, duplicates (12 checks)
```
The scripts expect PostgreSQL on socket /tmp, port 5544; change the connection in `dev/rest-shim.mjs` and `tests/e2e/flow_live.py` if yours differs.
