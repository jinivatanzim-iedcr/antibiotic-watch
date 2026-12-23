// Same formulas as the database (supabase/migrations/..._logic.sql); used for previews on the phone before a count is sent.
export const ANTIBIOTICS = ['amoxicillin', 'azithromycin', 'cefixime', 'ciprofloxacin', 'metronidazole', 'other_antibiotic']
export const MEDICINES = ['none', ...ANTIBIOTICS, 'not_written']
export const ACCESS = ['amoxicillin', 'metronidazole']
export const isAbx = (m) => ANTIBIOTICS.includes(m)
export const QUOTA = { cough_cold: 30, diarrhoea: 20, pneumonia: 10 }
export const PICKS = { cough_cold: 6, diarrhoea: 4 }   // 10 children: 5 go to the checker, 5 stay hidden for the supervisor

// red line = top of the 95% confidence interval around the district average
export function redLine(p, n, z = 1.96) {
  if (p == null || !n || n <= 0) return null
  return Math.min(1, p + z * Math.sqrt((p * (1 - p)) / n))
}
export function wilson(x, n, z = 1.96) {
  if (!n) return [null, null]
  const p = x / n, d = 1 + (z * z) / n, c = p + (z * z) / (2 * n)
  const h = z * Math.sqrt((p * (1 - p)) / n + (z * z) / (4 * n * n))
  return [Math.max(0, (c - h) / d), Math.min(1, (c + h) / d)]
}
// status of one week, given the previous week's indicator (same rules as app.recompute_week)
export function weekStatus({ x, n, p, baselineLastWeek, week, prev }) {
  if (!n) return { status: 'none', run: 0, limit: null, prop: null }
  const prop = x / n
  const limit = redLine(p, n)
  if (p == null || (baselineLastWeek && week <= baselineLastWeek)) return { status: 'baseline', run: 0, limit, prop }
  if (prop > limit) {
    const run = (prev?.above ? prev.run_above || 0 : 0) + 1
    return { status: run >= 2 ? 'red' : 'above', run, limit, prop, above: true }
  }
  return { status: 'within', run: 0, limit, prop, above: false }
}

// ---- dates as 'YYYY-MM-DD' strings ----
export const toISO = (d) => `${d.getUTCFullYear()}-${String(d.getUTCMonth() + 1).padStart(2, '0')}-${String(d.getUTCDate()).padStart(2, '0')}`
export const fromISO = (s) => new Date(s + 'T00:00:00Z')
export const addDays = (s, k) => { const d = fromISO(s); d.setUTCDate(d.getUTCDate() + k); return toISO(d) }
export const dow = (s) => fromISO(s).getUTCDay()
export function localToday() { const d = new Date(); return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}` }
export const weekOf = (s) => addDays(s, -((dow(s) + 1) % 7))           // Saturday on or before
export const lastEndedWeek = (s) => weekOf(addDays(s, -6))             // the week whose Thursday has passed
export const monthOf = (s) => s.slice(0, 8) + '01'
export const prevMonth = (s) => { const d = fromISO(monthOf(s)); d.setUTCMonth(d.getUTCMonth() - 1); return toISO(d) }
export const isFirstSaturdayOfMonth = (s) => dow(s) === 6 && Number(s.slice(8, 10)) <= 7

// ---- random choices for the count ----
export function randInt(lo, hi) {                // inclusive, uses the phone's secure random numbers
  const span = hi - lo + 1
  const a = new Uint32Array(1); crypto.getRandomValues(a)
  return lo + (a[0] % span)
}
export function randomPositions(k, max) {        // k distinct positions in 1..max
  const all = Array.from({ length: max }, (_, i) => i + 1)
  for (let i = all.length - 1; i > 0; i--) { const j = randInt(0, i); [all[i], all[j]] = [all[j], all[i]] }
  return all.slice(0, Math.min(k, max)).sort((a, b) => a - b)
}

// ---- text ----
const BN_DIGITS = '০১২৩৪৫৬৭৮৯'
export const bnDigits = (s) => String(s).replace(/[0-9]/g, (d) => BN_DIGITS[d])
export const pct = (v) => (v == null || Number.isNaN(v) ? '–' : Math.round(v * 100) + '%')
const MON_EN = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']
const MON_BN = ['জানুয়ারি', 'ফেব্রুয়ারি', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টেম্বর', 'অক্টোবর', 'নভেম্বর', 'ডিসেম্বর']
export function dateLabel(s, lang) {
  if (!s) return ''
  const d = fromISO(s.slice(0, 10)), day = d.getUTCDate(), m = d.getUTCMonth()
  return lang === 'bn' ? `${bnDigits(day)} ${MON_BN[m]}` : `${day} ${MON_EN[m]}`
}
export function monthLabel(s, lang) {
  const d = fromISO(s.slice(0, 10)), m = d.getUTCMonth(), y = d.getUTCFullYear()
  return lang === 'bn' ? `${MON_BN[m]} ${bnDigits(y)}` : `${MON_EN[m]} ${y}`
}
export function weekLabel(w, lang) {
  const e = addDays(w, 5), sameMonth = w.slice(5, 7) === e.slice(5, 7)
  const d1 = Number(w.slice(8, 10)), d2 = Number(e.slice(8, 10))
  if (lang === 'bn') return sameMonth ? `${bnDigits(d1)}–${bnDigits(d2)} ${MON_BN[fromISO(e).getUTCMonth()]}` : `${dateLabel(w, 'bn')}–${dateLabel(e, 'bn')}`
  return sameMonth ? `${d1}–${d2} ${MON_EN[fromISO(e).getUTCMonth()]}` : `${dateLabel(w, 'en')} – ${dateLabel(e, 'en')}`
}
