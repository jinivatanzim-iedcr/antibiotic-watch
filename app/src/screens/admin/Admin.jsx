// Admin: places, people, the district average (baseline) and settings. The Admin sees no count data.
import React, { useState } from 'react'
import { useStore, rows, enqueue } from '../../store/store.js'
import { useT } from '../../i18n.js'
import { Btn, Card, Choices, Field, Note, Pill, Empty } from '../../ui/kit.jsx'
import { dateLabel, weekLabel, pct } from '../../engine/calc.js'
import { byId, cornerName } from '../../select.js'

const ROLES = ['counter', 'checker', 'corner_provider', 'uhfpo', 'supervisor', 'civil_surgeon', 'admin']

export default function Admin() {
  const t = useT()
  const [tab, setTab] = useState('places')
  return (<>
    <nav className="tabs">{['places', 'people', 'baseline', 'settings'].map((k) => <button key={k} aria-pressed={tab === k} onClick={() => setTab(k)}>{t(k)}</button>)}</nav>
    {tab === 'places' && <Places />}{tab === 'people' && <People />}{tab === 'baseline' && <Baseline />}{tab === 'settings' && <Settings />}
  </>)
}

function Places() {
  const s = useStore(); const t = useT()
  const ups = rows(s, 'upazilas').sort((a, b) => a.name_en.localeCompare(b.name_en))
  const facs = rows(s, 'facilities'), corners = rows(s, 'corners')
  const [f, setF] = useState({ kind: 'upazila', name_en: '', name_bn: '', upazila_id: '', facility_id: '', facility_kind: 'UHC', has_serials: true })
  const ok = f.name_en && (f.kind === 'upazila' || (f.kind === 'facility' && f.upazila_id) || (f.kind === 'corner' && f.facility_id))
  return (<>
    <Card title={t('places')}>
      <ul className="list">{ups.map((u) => (<li key={u.id}><b>{u.name_en}</b> <span className="mut">{u.name_bn}</span>
        <ul>{facs.filter((x) => x.upazila_id === u.id).map((x) => <li key={x.id}>{x.name_en} ({x.kind}) — {corners.filter((c) => c.facility_id === x.id).map((c) => `${c.name_en}${c.has_serials ? '' : ' · no serials'}${c.active ? '' : ' · off'}`).join(', ') || '–'}</li>)}</ul></li>))}</ul>
    </Card>
    <Card title={t('addUpazila') + ' / ' + t('addFacility') + ' / ' + t('addCorner')}>
      <Choices value={f.kind} onChange={(v) => setF({ ...f, kind: v })} options={[{ value: 'upazila', label: t('addUpazila') }, { value: 'facility', label: t('addFacility') }, { value: 'corner', label: t('addCorner') }]} />
      {f.kind === 'facility' && <Field label={t('upazila')}><select value={f.upazila_id} onChange={(e) => setF({ ...f, upazila_id: e.target.value })}><option value="">–</option>{ups.map((u) => <option key={u.id} value={u.id}>{u.name_en}</option>)}</select></Field>}
      {f.kind === 'facility' && <Field label="Type"><select value={f.facility_kind} onChange={(e) => setF({ ...f, facility_kind: e.target.value })}><option>UHC</option><option>DH</option><option>other</option></select></Field>}
      {f.kind === 'corner' && <Field label={t('facility')}><select value={f.facility_id} onChange={(e) => setF({ ...f, facility_id: e.target.value })}><option value="">–</option>{facs.map((x) => <option key={x.id} value={x.id}>{x.name_en}</option>)}</select></Field>}
      <div className="grid2"><Field label={t('nameEn')}><input value={f.name_en} onChange={(e) => setF({ ...f, name_en: e.target.value })} /></Field>
        <Field label={t('nameBn')}><input value={f.name_bn} onChange={(e) => setF({ ...f, name_bn: e.target.value })} /></Field></div>
      {f.kind === 'corner' && <label className="row"><input type="checkbox" checked={f.has_serials} onChange={(e) => setF({ ...f, has_serials: e.target.checked })} /> {t('hasSerials')}</label>}
      <Btn kind="pri" disabled={!ok} onClick={async () => { await enqueue('aw_admin_save_place', f); setF({ ...f, name_en: '', name_bn: '' }) }}>{t('save')}</Btn>
    </Card>
  </>)
}

function People() {
  const s = useStore(); const t = useT()
  const me = s.cache.me
  const profiles = rows(s, 'profiles').sort((a, b) => (a.role + a.email).localeCompare(b.role + b.email))
  const invites = rows(s, 'invitations').filter((i) => !i.used_at)
  const ups = rows(s, 'upazilas'), corners = rows(s, 'corners').sort((a, b) => a.name_en.localeCompare(b.name_en))
  const cmap = byId(corners), umap = byId(ups)
  const [f, setF] = useState({ email: '', full_name: '', role: 'counter', upazila_id: '', corner_id: '' })
  const needCorner = ['counter', 'checker', 'corner_provider'].includes(f.role), needUp = ['uhfpo', 'supervisor'].includes(f.role)
  const ok = /.+@.+\..+/.test(f.email) && (!needCorner || f.corner_id) && (!needUp || f.upazila_id)
  const where = (p) => cmap[p.corner_id]?.name_en || umap[p.upazila_id]?.name_en || ''
  return (<>
    <Card title={t('invite')}>
      <p className="mut small">{t('inviteHelp')}</p>
      <div className="grid2"><Field label={t('email')}><input type="email" value={f.email} onChange={(e) => setF({ ...f, email: e.target.value })} /></Field>
        <Field label={t('fullName')}><input value={f.full_name} onChange={(e) => setF({ ...f, full_name: e.target.value })} /></Field></div>
      <Field label={t('role')}><select value={f.role} onChange={(e) => setF({ ...f, role: e.target.value })}>{ROLES.map((r) => <option key={r} value={r}>{t('role.' + r)}</option>)}</select></Field>
      {needCorner && <Field label={t('corner')}><select value={f.corner_id} onChange={(e) => setF({ ...f, corner_id: e.target.value })}><option value="">–</option>{corners.map((c) => <option key={c.id} value={c.id}>{c.name_en}</option>)}</select></Field>}
      {needUp && <Field label={t('upazila')}><select value={f.upazila_id} onChange={(e) => setF({ ...f, upazila_id: e.target.value })}><option value="">–</option>{ups.map((u) => <option key={u.id} value={u.id}>{u.name_en}</option>)}</select></Field>}
      <Btn kind="pri" disabled={!ok} onClick={async () => { await enqueue('aw_admin_invite', f); setF({ ...f, email: '', full_name: '' }) }}>{t('invite')}</Btn>
    </Card>
    <Card title={t('people')}>
      <div className="scroll"><table><tbody>
        {invites.map((i) => <tr key={i.email}><td>{i.full_name}<div className="small mut">{i.email}</div></td><td>{t('role.' + i.role)}</td><td>{cmap[i.corner_id]?.name_en || umap[i.upazila_id]?.name_en || ''}</td><td><Pill s="info">{t('invited')}</Pill></td></tr>)}
        {profiles.map((p) => <tr key={p.user_id}><td>{p.full_name}<div className="small mut">{p.email}</div></td><td>{t('role.' + p.role)}</td><td>{where(p)}</td>
          <td>{p.user_id === me.user_id ? <Pill s="within">{t('active')}</Pill> : <Btn onClick={() => enqueue('aw_admin_set_active', { user_id: p.user_id, active: !p.active })}>{p.active ? t('switchOff') : t('switchOn')}</Btn>}</td></tr>)}
      </tbody></table></div>
    </Card>
  </>)
}

function Baseline() {
  const s = useStore(); const t = useT()
  const d = Object.values(s.cache.tables.districts || {})[0]
  const bl = rows(s, 'baselines')
  const [ov, setOv] = useState({ cough_cold: '', diarrhoea: '' })
  return (<Card title={t('baseline')}>
    <p className="mut">p + 1.96 × √(p(1 − p)/n)</p>
    {bl.length ? bl.map((b) => <p key={b.illness}><b>{t('ill.' + b.illness)}</b>: {t.num(pct(Number(b.p)))} ({t.num(b.x)}/{t.num(b.n)}) · {t('lockedOn', { d: dateLabel(b.locked_at, t.lang), a: weekLabel(b.first_week, t.lang), b: weekLabel(b.last_week, t.lang) })}</p>)
      : <Note>{t('st.baseline')}</Note>}
    <p className="small mut">{t('overrideHelp')}</p>
    <div className="grid2">{['cough_cold', 'diarrhoea'].map((i) => <Field key={i} label={t('ill.' + i) + ' (0–1)'}><input inputMode="decimal" value={ov[i]} onChange={(e) => setOv({ ...ov, [i]: e.target.value })} /></Field>)}</div>
    <Btn kind="pri" onClick={() => enqueue('aw_admin_lock_baseline', { override: Object.fromEntries(Object.entries(ov).filter(([, v]) => v !== '').map(([k, v]) => [k, Number(v)])) })}>{t('lockBaseline')}</Btn>
    <p className="small mut">{d ? `${d.baseline_weeks}` : ''}</p>
  </Card>)
}

function Settings() {
  const s = useStore(); const t = useT()
  const d = Object.values(s.cache.tables.districts || {})[0] || { settings: {} }
  const st = d.settings || {}
  const [f, setF] = useState({ offline_days: st.offline_days ?? 14, auto_send_cards: !!st.auto_send_cards, blank_alarm: st.blank_alarm ?? 0.2,
    syrup_drop_ratio: st.syrup_drop_ratio ?? 0.5, syrup_stable_ratio: st.syrup_stable_ratio ?? 0.8, pilot_start: d.pilot_start || '' })
  return (<Card title={t('settings')}>
    <Field label={t('sPilot')}><input type="date" value={f.pilot_start} onChange={(e) => setF({ ...f, pilot_start: e.target.value })} /></Field>
    <Field label={t('sOfflineDays')}><input inputMode="numeric" value={f.offline_days} onChange={(e) => setF({ ...f, offline_days: e.target.value })} /></Field>
    <label className="row"><input type="checkbox" checked={f.auto_send_cards} onChange={(e) => setF({ ...f, auto_send_cards: e.target.checked })} /> {t('sAutoSend')}</label>
    <Field label={t('sBlank')}><input inputMode="decimal" value={f.blank_alarm} onChange={(e) => setF({ ...f, blank_alarm: e.target.value })} /></Field>
    <Field label={t('sSyrupDrop')}><input inputMode="decimal" value={f.syrup_drop_ratio} onChange={(e) => setF({ ...f, syrup_drop_ratio: e.target.value })} /></Field>
    <Field label={t('sSyrupStable')}><input inputMode="decimal" value={f.syrup_stable_ratio} onChange={(e) => setF({ ...f, syrup_stable_ratio: e.target.value })} /></Field>
    <p className="small mut">{t('proposalNote')}</p>
    <Btn kind="pri" onClick={() => enqueue('aw_admin_settings', { pilot_start: f.pilot_start, settings: { offline_days: Number(f.offline_days), auto_send_cards: f.auto_send_cards,
      blank_alarm: Number(f.blank_alarm), syrup_drop_ratio: Number(f.syrup_drop_ratio), syrup_stable_ratio: Number(f.syrup_stable_ratio) } })}>{t('save')}</Btn>
  </Card>)
}
