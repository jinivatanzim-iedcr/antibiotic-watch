// App state: who is signed in, the encrypted local copy of the data, the queue of unsent work, and sync.
import { useSyncExternalStore } from 'react'
import { getApi } from '../api/index.js'
import { idb } from './idb.js'
import * as C from './crypto.js'
import { OFFLINE_DAYS_DEFAULT } from '../config.js'

export const TABLES = ['districts', 'upazilas', 'facilities', 'corners', 'profiles', 'invitations', 'baselines', 'counts', 'count_rows', 'picks',
  'checks', 'check_answers', 'indicators', 'weekly_quality', 'flags', 'tasks', 'visits', 'messages', 'cards', 'receipts', 'monthly_dhis2', 'sync_conflicts']
const PK = {
  indicators: (r) => `${r.corner_id}|${r.week_start}|${r.illness}`,
  weekly_quality: (r) => `${r.corner_id}|${r.week_start}`,
  profiles: (r) => r.user_id,
  invitations: (r) => r.email,
  baselines: (r) => `${r.district_id}|${r.illness}`,
  monthly_dhis2: (r) => `${r.corner_id}|${r.month}`
}
const rowKey = (t, r) => (PK[t] ? PK[t](r) : r.id)
const emptyCache = () => ({ tables: {}, me: null, today: null, summary: [], lastPull: null, needFull: true })

let state = {
  status: 'boot',          // boot | signedOut | ready
  mode: null,
  lang: localStorage.getItem('aw-lang') || 'bn',
  session: null,           // { userId, email, offline }
  cache: emptyCache(),
  outbox: [],              // unsent writes, in order
  failed: [],              // writes the server refused (shown to the user)
  results: {},             // server answers for sent writes, by mutation id
  sync: { online: navigator.onLine, syncing: false, lastSync: null, needsLogin: false, error: null },
  demoOffline: false
}
let dek = null
const subs = new Set()
function set(patch) { state = { ...state, ...patch }; subs.forEach((f) => f()) }
function setSync(patch) { set({ sync: { ...state.sync, ...patch } }) }
export const getState = () => state
export function subscribe(f) { subs.add(f); return () => subs.delete(f) }
export function useStore(sel = (s) => s) { return sel(useSyncExternalStore(subscribe, getState)) }

// ---------- persistence (always encrypted) ----------
const uid = () => state.session?.userId
async function saveCache() { if (dek && uid()) await idb.set('cache:' + uid(), await C.seal(dek, state.cache)) }
async function saveQueue() { if (dek && uid()) await idb.set('queue:' + uid(), await C.seal(dek, { outbox: state.outbox, failed: state.failed, results: state.results })) }
export async function saveDraft(name, obj) { if (dek && uid()) await idb.set(`draft:${uid()}:${name}`, obj == null ? null : await C.seal(dek, obj)) }
export async function loadDraft(name) { if (!dek || !uid()) return null; try { return await C.open(dek, await idb.get(`draft:${uid()}:${name}`)) } catch { return null } }

// ---------- start-up, sign-in, sign-out ----------
export async function boot() {
  const api = await getApi()
  set({ mode: api.mode, status: 'signedOut' })
  window.addEventListener('online', () => { setSync({ online: true }); syncNow() })
  window.addEventListener('offline', () => setSync({ online: false }))
  setInterval(() => { if (state.status === 'ready') syncNow() }, 60000)
  if (api.mode === 'demo') api.warmUp?.((stage) => set({ demoStage: stage })).then(() => set({ demoStage: 'ready' })).catch((e) => set({ demoStage: 'error:' + e.message }))
}

export class LoginError extends Error { constructor(code, extra) { super(code); this.code = code; this.extra = extra } }

export async function signIn(email, password) {
  email = email.trim().toLowerCase()
  const api = await getApi()
  const acct = await idb.get('acct:' + email)
  let online = navigator.onLine && !state.demoOffline, s = null
  if (online) {
    try { s = await api.signIn(email, password) } catch (e) {
      if (e.kind === 'network') online = false
      else throw new LoginError('wrong_login', e.message)
    }
  }
  if (!online) {
    if (!acct) throw new LoginError('first_online')
    const days = (Date.now() - acct.lastOnline) / 86400000
    if (days > (acct.offlineDays || OFFLINE_DAYS_DEFAULT)) throw new LoginError('offline_expired', acct.offlineDays || OFFLINE_DAYS_DEFAULT)
  }
  const userId = online ? s.userId : acct.userId
  let salt = acct && acct.userId === userId ? acct.salt : C.randomB64()
  let key = null, stashed = false
  if (acct && acct.userId === userId) {
    try { key = await C.unwrapDek(acct.wrapped, await C.deriveKek(password, salt)) } catch {
      if (!online) throw new LoginError('wrong_password')
      // The password was changed elsewhere: keep the old encrypted records aside instead of deleting them.
      for (const k of ['cache:', 'queue:']) { const v = await idb.get(k + userId); if (v) await idb.set('stash:' + k + userId + ':' + Date.now(), v) }
      stashed = true
    }
  }
  if (!key) {
    salt = C.randomB64()
    const fresh = await C.newDek()
    const wrapped = await C.wrapDek(fresh, await C.deriveKek(password, salt))
    key = await C.unwrapDek(wrapped, await C.deriveKek(password, salt))
    await idb.set('acct:' + email, { email, userId, salt, wrapped, lastOnline: Date.now(), offlineDays: acct?.offlineDays || OFFLINE_DAYS_DEFAULT })
    if (stashed || !acct || acct.userId !== userId) { await idb.del('cache:' + userId); await idb.del('queue:' + userId) }
  } else if (online) {
    await idb.set('acct:' + email, { ...acct, lastOnline: Date.now() })
  }
  dek = key
  let cache = emptyCache(), queue = { outbox: [], failed: [], results: {} }
  try { cache = (await C.open(dek, await idb.get('cache:' + userId))) || cache } catch { /* unreadable: start fresh */ }
  try { queue = (await C.open(dek, await idb.get('queue:' + userId))) || queue } catch { /* ignore */ }
  cache.needFull = true
  set({ status: 'ready', session: { userId, email, offline: !online }, cache, outbox: queue.outbox || [], failed: queue.failed || [],
        results: queue.results || {}, stashed, sync: { ...state.sync, needsLogin: false, online } })
  if (cache.me?.language && !localStorage.getItem('aw-lang')) setLang(cache.me.language)
  if (online) await syncNow()
  return { offline: !online, stashed }
}

export async function signOut({ wipe = false } = {}) {
  const api = await getApi()
  if (wipe && uid()) {
    for (const k of await idb.keys()) if (String(k).includes(uid())) await idb.del(k)
    await idb.del('acct:' + state.session.email)
  }
  dek = null
  await api.signOut()
  set({ status: 'signedOut', session: null, cache: emptyCache(), outbox: [], failed: [], results: {} })
}

export function setLang(lang) { localStorage.setItem('aw-lang', lang); set({ lang }) }

export async function setDemoOffline(v) {
  const api = await getApi()
  api.setOfflineSim?.(v)
  set({ demoOffline: v })
  setSync({ online: !v && navigator.onLine })
  if (!v) syncNow()
}
export async function resetDemo() {
  const api = await getApi()
  await idb.clearAll()
  await api.reset?.()
  location.reload()
}

// ---------- writing: everything goes through the queue, so it works offline ----------
export async function enqueue(fn, payload, meta = {}) {
  const id = C.uuid()
  const m = { id, fn, p: { ...payload, mutation_id: id }, at: new Date().toISOString(), meta }
  set({ outbox: [...state.outbox, m] })
  await saveQueue()
  setTimeout(syncNow, 50)
  return m
}
export async function dropFailed(id) { set({ failed: state.failed.filter((f) => f.id !== id) }); await saveQueue() }

let syncing = null, again = false, retryTimer = null
export function syncNow() {
  if (syncing) { again = true; return syncing }      // a tap during a sync runs one more sync afterwards
  syncing = doSync().finally(() => { syncing = null; if (again) { again = false; syncNow() } })
  return syncing
}
function retrySoon() { clearTimeout(retryTimer); retryTimer = setTimeout(() => syncNow(), 15000) }
async function doSync() {
  if (state.status !== 'ready' || !dek) return
  if (!navigator.onLine || state.demoOffline) { setSync({ online: false }); return }
  const api = await getApi()
  setSync({ syncing: true, error: null })
  try {
    // 1. send queued writes, oldest first; the server ignores a write it has already seen (mutation_id)
    for (const m of [...state.outbox]) {
      let r
      try { r = await api.rpc(m.fn, m.p) } catch (e) {
        if (e.kind === 'network') { setSync({ online: false }); retrySoon(); return }
        if (e.kind === 'auth') { setSync({ needsLogin: true }); return }
        set({ outbox: state.outbox.filter((x) => x.id !== m.id), failed: [...state.failed, { ...m, kind: 'refused', error: e.message, when: new Date().toISOString() }] })
        await saveQueue(); continue
      }
      const results = { ...state.results, [m.id]: r }
      const patch = { outbox: state.outbox.filter((x) => x.id !== m.id), results }
      if (r?.status === 'conflict') patch.failed = [...state.failed, { ...m, kind: 'conflict', error: r.reason, when: new Date().toISOString() }]
      set(patch); await saveQueue()
    }
    // 2. fetch what changed since the last pull (the server's row rules decide what this person may see)
    const full = state.cache.needFull || !state.cache.lastPull
    const data = await api.rpc('aw_pull', { since: full ? null : state.cache.lastPull })
    set({ cache: merge(state.cache, data, full) })
    await saveCache()
    const days = Number(Object.values(state.cache.tables.districts || {})[0]?.settings?.offline_days) || OFFLINE_DAYS_DEFAULT
    const acct = await idb.get('acct:' + state.session.email)
    if (acct && acct.offlineDays !== days) await idb.set('acct:' + state.session.email, { ...acct, offlineDays: days })
    setSync({ online: true, lastSync: new Date().toISOString(), needsLogin: false })
    if (state.session.offline) set({ session: { ...state.session, offline: false } })
  } catch (e) {
    if (e.kind === 'network') { setSync({ online: false }); retrySoon() }
    else if (e.kind === 'auth') setSync({ needsLogin: true })
    else setSync({ error: e.message })
  } finally { setSync({ syncing: false }) }
}

function merge(cache, data, full) {
  const tables = full ? {} : { ...cache.tables }
  for (const t of TABLES) {
    const map = full ? {} : { ...(tables[t] || {}) }
    for (const r of data[t] || []) map[rowKey(t, r)] = r
    tables[t] = map
  }
  return { tables, me: data.me, today: data.today, summary: data.summary || [], lastPull: data.server_time, needFull: false }
}

// ---------- reading ----------
export const rows = (s, t) => Object.values(s.cache.tables[t] || {})

// Tests read the decrypted state of the demo build only (never in the live build).
if (import.meta.env.MODE === "demo") { window.__awState = getState; window.__awApi = getApi; window.__awSync = syncNow }
