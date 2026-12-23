// A tiny key-value store on the phone (IndexedDB). Sensitive values are encrypted before they get here.
const DB = 'aw-local', STORE = 'kv'
let dbp = null
function open() {
  if (dbp) return dbp
  dbp = new Promise((resolve, reject) => {
    if (typeof indexedDB === 'undefined') return reject(new Error('no IndexedDB'))
    const r = indexedDB.open(DB, 1)
    r.onupgradeneeded = () => r.result.createObjectStore(STORE)
    r.onsuccess = () => resolve(r.result)
    r.onerror = () => reject(r.error)
  })
  return dbp
}
const mem = new Map()       // used only where the browser offers no IndexedDB (some locked-down frames)
let useMem = false
async function tx(mode, fn) {
  if (!useMem) { try { await open() } catch { useMem = true } }
  if (useMem) { const store = { get: (k) => ({ result: mem.get(k) }), put: (v, k) => { mem.set(k, v) }, delete: (k) => mem.delete(k), getAllKeys: () => ({ result: [...mem.keys()] }) }; return fn(store)?.result }
  const db = await open()
  return new Promise((resolve, reject) => {
    const t = db.transaction(STORE, mode)
    const out = fn(t.objectStore(STORE))
    t.oncomplete = () => resolve(out?.result)
    t.onerror = () => reject(t.error)
    t.onabort = () => reject(t.error)
  })
}
export const idb = {
  get: (k) => tx('readonly', (s) => s.get(k)),
  set: (k, v) => tx('readwrite', (s) => s.put(v, k)),
  del: (k) => tx('readwrite', (s) => s.delete(k)),
  keys: () => tx('readonly', (s) => s.getAllKeys()),
  async clearAll() { mem.clear(); if (useMem) return; const db = await open(); db.close(); dbp = null; await new Promise((r) => { const q = indexedDB.deleteDatabase(DB); q.onsuccess = q.onerror = q.onblocked = () => r() }) }
}
