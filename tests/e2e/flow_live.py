# Live build against a central PostgreSQL (through dev/rest-shim.mjs): two phones, offline work, conflicts, duplicates.
import asyncio, sys, subprocess, json
sys.path.insert(0, 'tests/e2e')
from lib import Run
URL = 'http://localhost:4174/'
R = {}
def ok(name, cond, extra=''):
    R[name] = bool(cond); print(('PASS ' if cond else 'FAIL ') + name, extra)
def sql(q):
    return subprocess.run(['psql', '-h', '/tmp', '-p', '5544', '-U', 'postgres', '-d', 'aw', '-Atc', q], capture_output=True, text=True).stdout.strip()
WEEK = sql("select app.week_of(app.today())")

async def login(pg, email, pw='demo1234', expect='header.top'):
    await pg.goto(URL)
    await pg.wait_for_selector('form.card', timeout=30000)
    b = pg.locator('button:has-text("English")')
    if await b.count(): await b.first.click()
    await pg.fill('input[type=email]', email); await pg.fill('input[type=password]', pw)
    await pg.click('form button[type=submit]')
    await pg.wait_for_selector(expect, timeout=30000)

async def tap(pg, illness, medicine, ref):
    """One register row: illness, medicine, and the serial number if the app asks for it."""
    await pg.click(f'.choices button:has-text("{illness}")')
    if illness == 'Not counted':
        await pg.wait_for_timeout(80); return
    await pg.wait_for_selector('text=Which medicine was given?')
    await pg.click(f'.choices button:has-text("{medicine}")')
    await pg.wait_for_selector('text=Which medicine was given?', state='detached')
    if await pg.locator('button:has-text("Lock this answer")').count():
        await pg.locator('.card input').last.fill(str(ref)); await pg.click('button:has-text("Lock this answer")')
        await pg.wait_for_selector('button:has-text("Lock this answer")', state='detached')

async def short_count(pg, first, rows=12):
    await pg.click('.tile >> nth=0')
    try:
        await pg.wait_for_selector('text=Week to count', timeout=15000)
    except Exception:
        await pg.screenshot(path=f'/tmp/weekfail_{first}.png', full_page=True); print('hash:', await pg.evaluate('location.hash')); raise
    await pg.click('button:has-text("Start the count")')
    await pg.fill('label:has-text("First serial") input', str(first)); await pg.fill('label:has-text("Last serial") input', str(first + 199))
    await pg.click('button:has-text("Pick a random starting child")'); await pg.click('button:has-text("Start the count")')
    for k in range(1, rows + 1):
        try:
            await tap(pg, 'Cough or cold' if k % 4 else 'Diarrhoea without blood', 'Azithromycin' if k % 3 == 0 else 'No antibiotic', first + k)
        except Exception:
            await pg.screenshot(path=f'/tmp/tapfail_{first}.png', full_page=True); print('tap failed at row', k); raise
    await pg.click('button:has-text("No more rows: end the count")')
    for _ in range(60):
        if await pg.locator('label:has-text("syrup") input').count(): break
        if await pg.locator('button:has-text("Lock this answer")').count():
            await pg.locator('.card input').last.fill(str(first + 500 + _)); await pg.click('button:has-text("Lock this answer")')
        await pg.wait_for_timeout(150)
    await pg.fill('label:has-text("syrup") input', '40')
    await pg.click('button:has-text("Save the count")')
    await pg.wait_for_selector('text=Counted', timeout=15000)

async def main():
    sql(f"delete from public.counts where week_start = '{WEEK}' and corner_id in (select id from corners where name_en in ('UHC D','UHC E'))")
    sql("delete from public.sync_conflicts")
    async with Run() as r:
        # ---------- phone A: counter of UHC D, works offline ----------
        A, pa = await r.page(420, 860)
        await login(pa, 'counter.d@demo.aw', expect='.tile')
        await pa.evaluate('navigator.serviceWorker.ready.then(() => true)')
        await A.set_offline(True); await pa.wait_for_timeout(300)
        await short_count(pa, 3001)
        bar = await pa.locator('.syncbar').inner_text()
        ok('A offline: count kept on the phone', 'Offline' in bar and '1 saved on this phone' in bar, bar.replace('\n', ' '))
        # close and reopen the app with no internet: nothing is lost
        await pa.reload(); await pa.wait_for_selector('form.card', timeout=15000)
        await login(pa, 'counter.d@demo.aw', expect='.syncbar')
        bar = await pa.locator('.syncbar').inner_text()
        ok('A offline: app reopened and signed in offline', await pa.locator('text=Signed in offline').count() == 1, '')
        ok('A offline: saved count survived the restart', '1 saved on this phone' in bar, bar.replace('\n', ' '))
        ok('server has nothing from A yet', sql(f"select count(*) from counts c join corners k on k.id=c.corner_id where k.name_en='UHC D' and week_start='{WEEK}'") == '0',
           sql(f"select first_serial, submitted_at, now() from counts c join corners k on k.id=c.corner_id where k.name_en='UHC D' and week_start='{WEEK}'"))
        # ---------- phone B: same counter, another phone, online, counts the same week first ----------
        B, pb = await r.page(420, 860)
        await login(pb, 'counter.d@demo.aw', expect='.tile')
        await short_count(pb, 4001)
        try:
            await pb.wait_for_selector('text=Everything sent', timeout=20000)
        except Exception:
            await pb.screenshot(path='/tmp/live_b.png', full_page=True); print(r.errs[-5:]); raise
        ok('B online: count reached the server', sql(f"select count(*) from counts c join corners k on k.id=c.corner_id where k.name_en='UHC D' and week_start='{WEEK}'") == '1')
        # ---------- A comes back online: conflict, no duplicate ----------
        await A.set_offline(False); await pa.wait_for_timeout(500)
        await pa.click('button:has-text("Sync now")')
        await pa.wait_for_selector('text=already counted for this corner', timeout=20000)
        ok('A online: conflict shown to the counter', True)
        ok('no duplicate count on the server', sql(f"select count(*) from counts c join corners k on k.id=c.corner_id where k.name_en='UHC D' and week_start='{WEEK}'") == '1')
        ok('conflict kept for the UH&FPO', sql("select count(*) from sync_conflicts where reason='week_already_counted'") == '1')
        # ---------- phone C: the answer is lost on the way back, the phone re-sends ----------
        C, pc = await r.page(420, 860)
        await login(pc, 'counter.e@demo.aw', expect='.tile')
        lost = {'n': 0}
        async def drop_answer(route):
            await route.fetch()            # the server receives and saves the count ...
            lost['n'] += 1
            await route.abort()            # ... but the phone never hears back
        await pc.route('**/rest/v1/rpc/aw_submit_count', drop_answer)
        await short_count(pc, 5001)
        await pc.wait_for_timeout(1500)
        await pc.unroute('**/rest/v1/rpc/aw_submit_count')
        bar = await pc.locator('.syncbar').inner_text()
        ok('C: answer lost, count still queued on the phone', lost['n'] >= 1 and '1 saved' in bar, bar.replace('\n', ' '))
        await pc.click('button:has-text("Sync now")')
        try:
            await pc.wait_for_selector('text=Everything sent', timeout=20000)
        except Exception:
            await pc.screenshot(path='/tmp/live_c.png', full_page=True); print([e for e in r.errs][-6:]); raise
        ok('C: re-sent without creating a duplicate', sql(f"select count(*) from counts c join corners k on k.id=c.corner_id where k.name_en='UHC E' and week_start='{WEEK}'") == '1'
           and await pc.locator('text=Not accepted').count() == 0)
        # ---------- offline sign-in expires after 14 days ----------
        await pa.evaluate("""() => new Promise((res) => { const q = indexedDB.open('aw-local'); q.onsuccess = () => { const db = q.result;
            const t = db.transaction('kv', 'readwrite'), s = t.objectStore('kv'), g = s.get('acct:counter.d@demo.aw');
            g.onsuccess = () => { const a = g.result; a.lastOnline = Date.now() - 20 * 86400000; s.put(a, 'acct:counter.d@demo.aw') }; t.oncomplete = () => res(true) } })""")
        await A.set_offline(True)
        await pa.click('header.top button:has-text("Sign out")'); await pa.wait_for_selector('form.card')
        await pa.fill('input[type=email]', 'counter.d@demo.aw'); await pa.fill('input[type=password]', 'demo1234'); await pa.click('form button[type=submit]')
        await pa.wait_for_selector('.note.bad', timeout=15000)
        ok('offline sign-in refused after 20 days', 'days after the last online sign-in' in await pa.locator('.note.bad').inner_text())
        # wrong password offline
        await A.set_offline(False)
        # ---------- civil surgeon cannot write, even by calling the API directly ----------
        tok = json.loads(subprocess.run(['curl', '-s', '-X', 'POST', 'http://localhost:54321/auth/v1/token?grant_type=password', '-H', 'content-type: application/json',
              '-d', '{"email":"civil.surgeon@demo.aw","password":"demo1234"}'], capture_output=True, text=True).stdout)['access_token']
        out = subprocess.run(['curl', '-s', '-X', 'POST', 'http://localhost:54321/rest/v1/rpc/aw_submit_count', '-H', 'content-type: application/json', '-H', 'authorization: Bearer ' + tok,
              '-d', json.dumps({'p': {'mutation_id': '00000000-0000-4000-8000-000000000001', 'id': '00000000-0000-4000-8000-000000000002', 'corner_id': sql("select id from corners where name_en='UHC A'"), 'week_start': WEEK, 'mode': 'serial', 'rows': []}})], capture_output=True, text=True).stdout
        ok('civil surgeon: API refuses a count', 'AW_FORBIDDEN' in out, out[:80])
        print('browser errors:', [e for e in r.errs if 'Failed to fetch' not in e and 'ERR_INTERNET_DISCONNECTED' not in e and 'net::' not in e][:5])
        print('SUMMARY', sum(R.values()), 'of', len(R), 'passed')
if __name__ == "__main__": asyncio.run(main())
