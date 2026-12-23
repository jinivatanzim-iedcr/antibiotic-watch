import asyncio, time
from playwright.async_api import async_playwright
URL = 'http://localhost:4173/'
class Run:
    async def __aenter__(self):
        self.p = await async_playwright().start()
        self.b = await self.p.chromium.launch()
        self.errs = []
        return self
    async def page(self, w=1200, h=900):
        ctx = await self.b.new_context(viewport={'width': w, 'height': h})
        pg = await ctx.new_page()
        pg.on('pageerror', lambda e: self.errs.append('pageerror: ' + str(e)))
        pg.on('console', lambda m: self.errs.append('console: ' + m.text) if m.type == 'error' else None)
        return ctx, pg
    async def __aexit__(self, *a):
        await self.b.close(); await self.p.stop()
async def login(pg, email, en=True):
    await pg.goto(URL)
    btn = pg.locator(f'button:has-text("{email}")')
    await btn.wait_for(state='visible', timeout=60000)
    for _ in range(240):
        if await btn.is_enabled(): break
        await asyncio.sleep(0.5)
    await pg.wait_for_selector('form.card', timeout=30000)
    if en:
        b = pg.locator('button:has-text("English")')
        if await b.count(): await b.first.click()
    await btn.click()
    await pg.wait_for_selector('header.top', timeout=60000)
    await pg.wait_for_selector('.tile, main .card', timeout=60000)
