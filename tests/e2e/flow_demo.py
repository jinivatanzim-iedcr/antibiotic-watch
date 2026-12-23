# End-to-end in the demo build: counter -> checker -> differences -> UH&FPO -> provider -> supervisor visit, plus role screens.
import asyncio, sys, re, json
sys.path.insert(0, 'tests/e2e')
from lib import Run, login
R = {}
def ok(name, cond, extra=''):
    R[name] = bool(cond); print(('PASS ' if cond else 'FAIL ') + name, extra)

async def state(pg, js):
    return await pg.evaluate('() => { const s = window.__awState(); return (' + js + ') }')

async def settle(pg):
    await pg.wait_for_timeout(200)
    await pg.wait_for_function('() => { const s = window.__awState(); return s.outbox.length === 0 && !s.sync.syncing }', timeout=30000)
    await pg.evaluate('async () => { await window.__awSync() }')

async def signout(pg):
    await pg.click('header.top button:has-text("Sign out")')
    await pg.wait_for_selector('form.card', timeout=20000)

async def do_count(pg, first, last, max_rows=None, abx_every=4):
    await pg.click('button:has-text("Start the count")')
    await pg.fill('label:has-text("First serial") input', str(first))
    await pg.fill('label:has-text("Last serial") input', str(last))
    await pg.click('button:has-text("Pick a random starting child")')
    await pg.click('button:has-text("Start the count")')
    k = 0; picks = 0
    while True:
        k += 1
        if await pg.locator('text=All counted').count(): break
        if max_rows and k > max_rows:
            await pg.click('button:has-text("No more rows: end the count")'); break
        if await pg.locator('button:has-text("Lock this answer")').count():
            head = await pg.locator('.card h2').first.inner_text()
            serial = re.search(r'(\d+)', head).group(1)
            await pg.fill('.card input', serial); await pg.click('button:has-text("Lock this answer")'); picks += 1; continue
        if await pg.locator('text=Which medicine was given?').count():
            med = 'Azithromycin' if k % abx_every == 0 else 'No antibiotic'
            await pg.click(f'.choices button:has-text("{med}")'); continue
        choice = 'Not counted' if k % 7 == 0 else None
        if not choice:
            for c in ['Cough or cold', 'Diarrhoea without blood']:
                b = pg.locator(f'.choices button:has-text("{c}")').first
                if await b.is_enabled(): choice = c; break
        if not choice or (k % 11 == 0 and await pg.locator('.choices button:has-text("Pneumonia")').first.is_enabled()):
            choice = 'Pneumonia' if await pg.locator('.choices button:has-text("Pneumonia")').first.is_enabled() else 'Not counted'
        await pg.click(f'.choices button:has-text("{choice}")')
    if await pg.locator('button:has-text("Next")').count(): await pg.click('button:has-text("Next")')
    # top-up picks if the count ended early
    while await pg.locator('text=still need a serial number').count():
        lab = await pg.locator('.card label span').first.inner_text()
        await pg.fill('.card input', '9' + str(k)); k += 1
        await pg.click('button:has-text("Lock this answer")')
    await pg.fill('label:has-text("syrup") input', '44')
    await pg.click('button:has-text("Save the count")')
    return picks

async def main():
    async with Run() as r:
        ctx, pg = await r.page(1100, 900)
        await pg.goto('http://localhost:4173/'); await pg.evaluate('async () => { const a = await window.__awApi(); await a.reset() }')
        # ---- counter: full Saturday count of the current week ----
        await login(pg, 'counter.c@demo.aw')
        await pg.click('.tile >> nth=0')
        picks = await do_count(pg, 2001, 2440)
        await pg.wait_for_selector('text=Counted', timeout=20000)
        await settle(pg)
        n = await state(pg, "Object.values(s.cache.tables.counts).length")
        ok('counter: count saved and sent', n == 17, f'counts={n}, picks typed during count={picks}')
        print('failed:', await state(pg, "s.failed.map(f => f.error)"))
        rows = await state(pg, "(() => { const id = Object.values(s.cache.tables.counts).sort((a,b)=>b.week_start.localeCompare(a.week_start))[0].id; const rs = Object.values(s.cache.tables.count_rows).filter(r => r.count_id === id); return {c: rs.filter(r=>r.illness==='cough_cold').length, d: rs.filter(r=>r.illness==='diarrhoea').length, p: rs.filter(r=>r.illness==='pneumonia').length, picks: rs.filter(r=>r.is_pick).length} })()")
        ok('counter: 30 cough/cold + 20 diarrhoea counted, 10 picked', rows['c'] == 30 and rows['d'] == 20 and rows['picks'] == 10, str(rows))
        ok('counter: cannot see how picks were split', await state(pg, "Object.keys(s.cache.tables.picks).length") == 0)
        await signout(pg)
        # ---- checker: blind double check ----
        await login(pg, 'checker.c@demo.aw')
        await pg.click('.tile >> nth=0'); await pg.wait_for_selector('text=Counts waiting for your check')
        await pg.screenshot(path='/tmp/checker.png'); await pg.click('li:has-text("19") button:has-text("Next")')
        ok('checker: sees 5 serial numbers', await pg.locator('.rowhead').count() == 5)
        ok('checker: cannot read counter answers', await state(pg, "Object.keys(s.cache.tables.count_rows).length") == 0)
        for i in range(5):
            blk = pg.locator('.card > div:has(.rowhead)').nth(i)
            await blk.locator('button:has-text("Cough or cold")').click()
            await blk.locator('button:has-text("No antibiotic")').click()
        await pg.click('button:has-text("Send the double check")')
        await settle(pg)
        res = await state(pg, "Object.values(s.cache.tables.checks).sort((a,b)=>b.week_start.localeCompare(a.week_start))[0]")
        print('checker answers:', await state(pg, "Object.values(s.cache.tables.check_answers).filter(a => a.week_start >= '2026-12-19').map(a => [a.ref, a.counter_illness, a.counter_medicine, a.illness, a.medicine, a.match])"))
        ok('checker: result computed by server', res and res['matches'] + res['differs'] == 5, f"matches={res['matches']} differs={res['differs']} outcome={res['outcome']}")
        diffs = await pg.locator('text=Answers that differ').count()
        await signout(pg)
        # ---- counter resolves differences with the checker ----
        await login(pg, 'counter.c@demo.aw')
        await pg.click('.tile >> nth=0'); await pg.wait_for_selector('text=Week to count')
        print('counter sees answers:', await state(pg, "Object.values(s.cache.tables.check_answers).map(a => [a.ref, a.counter_illness, a.counter_medicine, a.illness, a.medicine, a.match, a.resolved])"))
        await pg.screenshot(path='/tmp/counter_diff.png', full_page=True)
        nd = await pg.locator('button:has-text("The counter’s answer is right")').count()
        ok('counter: sees only the differing children', nd == res['differs'], f'shown={nd}')
        for _ in range(nd):
            await pg.locator('button:has-text("The counter’s answer is right")').first.click()
            await pg.wait_for_timeout(300)
        await settle(pg)
        st = await state(pg, "Object.values(s.cache.tables.counts).sort((a,b)=>b.week_start.localeCompare(a.week_start))[0]")
        ok('count released after the check', st['released_at'] is not None, f"check_status={st['check_status']}")
        await pg.click('button:has-text("Card for the corner") >> nth=0')
        ok('counter: card for printing', await pg.locator('.a5').count() == 1)
        await signout(pg)
        # ---- UH&FPO: message, send card, assign the red-flag visit ----
        await login(pg, 'uhfpo.c@demo.aw')
        await pg.click('.tile >> nth=1')
        txt = await pg.locator('.list li').first.inner_text()
        ok('UH&FPO: Saturday message for the new week', '19' in txt and 'Cough or cold' in txt, txt[:120].replace('\n', ' '))
        await pg.locator('button:has-text("Send the card to the corner")').first.click()
        await settle(pg)
        await pg.click('.tabs button:has-text("Tasks")')
        sel = pg.locator('li:has-text("Red flag visit") select')
        mo = await sel.locator('option').nth(2).get_attribute('value')
        await sel.select_option(mo)
        await settle(pg)
        ok('UH&FPO: red-flag task assigned', await state(pg, "Object.values(s.cache.tables.tasks).some(t => t.kind === 'red_flag' && t.status === 'open' && t.assigned_to)"))
        await signout(pg)
        # ---- provider: receives the card and taps received ----
        await login(pg, 'provider.c@demo.aw')
        await pg.click('.tile >> nth=0'); await pg.wait_for_selector('.a5', timeout=15000)
        await pg.screenshot(path='/tmp/provider.png', full_page=True)
        ok('provider: card shown', await pg.locator('.a5').count() == 1)
        await pg.click('button:has-text("Received")')
        await settle(pg)
        ok('provider: receipt saved', await pg.locator('text=You tapped received').count() == 1)
        await signout(pg)
        # ---- supervisor (MO): visit with parent check and blind recount ----
        await login(pg, 'mo.c@demo.aw')
        await pg.click('.tile >> nth=0')
        ok('MO: cannot read counter answers', await state(pg, "Object.keys(s.cache.tables.count_rows).length") == 0)
        await pg.click('li:has-text("Red flag visit") button:has-text("Start the visit")')
        for i in range(5):
            card = pg.locator('.card').nth(2)
            hdr = card.locator('.rowhead').nth(i)
            blk = card.locator(':scope > div:has(.rowhead)').nth(i)
            await blk.locator('button:has-text("Cough or cold")').click()
            await blk.locator('button:has-text("No antibiotic")').click()
        par = pg.locator('details').first
        await par.locator('button:has-text("Cough or cold")').nth(0).click(); await par.locator('button:has-text("Amoxicillin")').nth(0).click()
        await par.locator('input').fill('2105')
        await par.locator('button:has-text("Cough or cold")').nth(1).click(); await par.locator('button:has-text("No antibiotic")').nth(1).click()
        await pg.click('button:has-text("Real prescribing problem")')
        await pg.click('button:has-text("Parents asked for it")')
        await pg.fill('textarea', 'Use the card sentence with parents.')
        await pg.click('button:has-text("Save the visit")')
        await settle(pg)
        v = await state(pg, "Object.values(s.cache.tables.visits)[0]")
        ok('MO: visit saved, task closed', v and v['result'] == 'real_prescribing', f"parent {v and v['parent_matches']}/{v and v['parent_total']} recount {v and v['recount_matches']}/{v and v['recount_total']} on_time={v and v['on_time']}")
        await signout(pg)
        # ---- civil surgeon: dashboard only ----
        await login(pg, 'civil.surgeon@demo.aw')
        ok('civil surgeon: only the dashboard tile', await pg.locator('.tile').count() == 1)
        await pg.goto('http://localhost:4173/#/c1'); await pg.wait_for_timeout(500)
        ok('civil surgeon: Component 1 address shows home only', await pg.locator('text=Start the count').count() == 0 and await pg.locator('.tile').count() == 1)
        ok('civil surgeon: no counts, rows or messages on the phone', await state(pg, "['counts','count_rows','messages','picks'].every(t => Object.keys(s.cache.tables[t]||{}).length===0)"))
        await pg.goto('http://localhost:4173/#/c3'); await pg.wait_for_selector('svg[role=img]')
        ok('civil surgeon: heatmap has 9 corners', await pg.locator('table.heat tbody tr').count() == 9)
        try:
            await pg.evaluate("async () => { const a = await window.__awApi(); return a.rpc('aw_submit_count', {mutation_id: crypto.randomUUID(), id: crypto.randomUUID(), corner_id: Object.keys(window.__awState().cache.tables.corners)[0], week_start: '2026-12-19', mode:'serial', rows: []}) }")
            ok('civil surgeon: server refuses a count', False)
        except Exception as e:
            ok('civil surgeon: server refuses a count', 'FORBIDDEN' in str(e) or 'cannot' in str(e), str(e)[:90])
        await pg.screenshot(path='/tmp/cs_dash.png', full_page=False)
        print('browser errors:', [e for e in r.errs if 'favicon' not in e][:5])
        print('SUMMARY', sum(R.values()), 'of', len(R), 'passed')
asyncio.run(main())
