// Small read helpers over the local copy of the data.
import { rows } from './store/store.js'
export const byId = (list, k = 'id') => Object.fromEntries(list.map((r) => [r[k], r]))
export const cornerName = (c, lang) => (c ? (lang === 'bn' ? c.name_bn || c.name_en : c.name_en) : '')
export function placeOf(s) {
  const me = s.cache.me
  if (!me) return ''
  const c = s.cache.tables.corners?.[me.corner_id], u = s.cache.tables.upazilas?.[me.upazila_id], d = s.cache.tables.districts?.[me.district_id]
  const L = s.lang === 'bn'
  return [c && (L ? c.name_bn || c.name_en : c.name_en), !c && u && (L ? u.name_bn || u.name_en : u.name_en), d && (L ? d.name_bn || d.name_en : d.name_en)].filter(Boolean).join(' · ')
}
export const indicatorsFor = (s, cornerId, illness) => rows(s, 'indicators').filter((i) => i.corner_id === cornerId && i.illness === illness).sort((a, b) => a.week_start.localeCompare(b.week_start))
export const baselineFor = (s, illness) => rows(s, 'baselines').find((b) => b.illness === illness)
export const districtSettings = (s) => Object.values(s.cache.tables.districts || {})[0]?.settings || {}
export const today = (s) => s.cache.today || new Date().toISOString().slice(0, 10)
