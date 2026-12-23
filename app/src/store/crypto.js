// Records saved on the phone are encrypted (AES-GCM). The key is unlocked with the user's password,
// so the phone can be used offline after one online sign-in, and a lost phone does not expose the records.
const te = new TextEncoder(), td = new TextDecoder()
const b64 = (buf) => btoa(String.fromCharCode(...new Uint8Array(buf)))
const unb64 = (s) => Uint8Array.from(atob(s), (c) => c.charCodeAt(0))
const ITER = 210000

export function randomB64(n = 16) { return b64(crypto.getRandomValues(new Uint8Array(n))) }

export async function deriveKek(password, saltB64) {
  const base = await crypto.subtle.importKey('raw', te.encode(password), 'PBKDF2', false, ['deriveKey'])
  return crypto.subtle.deriveKey({ name: 'PBKDF2', salt: unb64(saltB64), iterations: ITER, hash: 'SHA-256' },
    base, { name: 'AES-GCM', length: 256 }, false, ['wrapKey', 'unwrapKey'])
}
export async function newDek() {
  return crypto.subtle.generateKey({ name: 'AES-GCM', length: 256 }, true, ['encrypt', 'decrypt'])
}
export async function wrapDek(dek, kek) {
  const iv = crypto.getRandomValues(new Uint8Array(12))
  const data = await crypto.subtle.wrapKey('raw', dek, kek, { name: 'AES-GCM', iv })
  return { iv: b64(iv), data: b64(data) }
}
export async function unwrapDek(w, kek) {
  return crypto.subtle.unwrapKey('raw', unb64(w.data), kek, { name: 'AES-GCM', iv: unb64(w.iv) },
    { name: 'AES-GCM', length: 256 }, false, ['encrypt', 'decrypt'])
}
export async function seal(dek, obj) {
  const iv = crypto.getRandomValues(new Uint8Array(12))
  const ct = await crypto.subtle.encrypt({ name: 'AES-GCM', iv }, dek, te.encode(JSON.stringify(obj)))
  return { iv: b64(iv), ct: b64(ct) }
}
export async function open(dek, box) {
  if (!box) return null
  const pt = await crypto.subtle.decrypt({ name: 'AES-GCM', iv: unb64(box.iv) }, dek, unb64(box.ct))
  return JSON.parse(td.decode(pt))
}
export function uuid() {
  if (crypto.randomUUID) return crypto.randomUUID()
  const b = crypto.getRandomValues(new Uint8Array(16)); b[6] = (b[6] & 15) | 64; b[8] = (b[8] & 63) | 128
  const h = [...b].map((x) => x.toString(16).padStart(2, '0')).join('')
  return `${h.slice(0, 8)}-${h.slice(8, 12)}-${h.slice(12, 16)}-${h.slice(16, 20)}-${h.slice(20)}`
}
