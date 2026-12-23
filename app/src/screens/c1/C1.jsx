import React, { useEffect, useState } from 'react'
import { useStore, rows, loadDraft, saveDraft, enqueue } from '../../store/store.js'
import { useT } from '../../i18n.js'
import { Btn, Card, Choices, Field, Note, Pill, Empty, ConfirmBtn } from '../../ui/kit.jsx'
import { uuid } from '../../store/crypto.js'
import CountWizard, { newDraft } from './CountWizard.jsx'
import CardView, { provisionalPayload } from '../../ui/CardView.jsx'
import { lastEndedWeek, weekOf, weekLabel, pct, prevMonth, monthLabel, MEDICINES, localToday } from '../../engine/calc.js'
import { byId, cornerName, districtSettings } from '../../select.js'

export default function C1() {
  const role = useStore((s) => s.cache.me?.role)
  if (role === 'counter') return <CounterHome />
  if (role === 'checker') return <CheckerHome />
  return <UhfpoCounts />
}

// ---------------- counter ----------------
function CounterHome() {
  const s = useStore(); const t = useT()
  const me = s.cache.me, corner = s.cache.tables.corners?.[me.corner_id]
  const today = s.cache.today || localToday()
  const week = districtSettings(s).allow_current_week ? weekOf(today) : lastEndedWeek(today)
  const [draft, setDraft] = useState(undefined)
  const [showCard, setShowCard] = useState(null)
  useEffect(() => { loadDraft('count').then((d) => setDraft(d || null)) }, [])
  const counts = rows(s, 'counts').filter((c) => c.corner_id === me.corner_id).sort((a, b) => b.week_start.localeCompare(a.week_start))
  const pending = s.outbox.filter((m) => m.fn === 'aw_submit_count')
  const done = counts.find((c) => c.week_start === week) || pending.find((m) => m.p.week_start === week)
  const inds = rows(s, 'indicators').filter((i) => i.corner_id === me.corner_id)
  const cards = byId(rows(s, 'cards').filter((k) => k.corner_id === me.corner_id), 'week_start')
  if (draft === undefined) return <p>{t('loading')}</p>
  if (draft && !draft._hidden) return <CountWizard draft={draft} onDone={() => setDraft(null)} onCancel={() => loadDraft('count').then((x) => setDraft(x ? { ...x, _hidden: true } : null))} />
  return (<>
    {showCard && (<Card title={t('printCard')} right={<><Btn onClick={() => print()}>{t('print')}</Btn> <Btn onClick={() => setShowCard(null)}>{t('back')}</Btn></>}>
      <CardView payload={showCard.payload} provisional={showCard.provisional} lang="bn" /></Card>)}
    <Card title={`${t('thisWeek')}: ${weekLabel(week, t.lang)}`}>
      {done ? (<>
        <Note kind="ok">{t('countDone')}{done.fn ? ' · ' + t('countSaved') : ''}</Note>
        {!done.fn && <p><Pill s="info">{t('chk.' + done.check_status)}</Pill> {!done.released_at && done.no_checker_today === false && <span className="mut small">{t('chk.pending')}</span>}</p>}
        {done.fn && <Btn onClick={() => setShowCard({ payload: provisionalPayload({ corner, week, provisional: done.meta.provisional }), provisional: true })}>{t('printCard')}</Btn>}
      </>) : (<>
        {draft ? (<div className="row"><Btn kind="pri" onClick={() => setDraft({ ...draft, _hidden: false })}>{t('continueCount')}</Btn>
          <ConfirmBtn again={t('tapAgain')} onConfirm={async () => { await saveDraft('count', null); setDraft(null) }}>{t('discardDraft')}</ConfirmBtn></div>)
          : <Btn kind="pri" onClick={async () => { const d = newDraft(week, me.corner_id); await saveDraft('count', d); setDraft(d) }}>{t('startCount')}</Btn>}
      </>)}
    </Card>
    <Differences />
    <Dhis2 cornerId={me.corner_id} />
    <Card title={t('history')}>
      {!counts.length && !pending.length && <Empty>{t('nothingYet')}</Empty>}
      <ul className="list">
        {pending.map((m) => <li key={m.id}><b>{weekLabel(m.p.week_start, t.lang)}</b> · <Pill s="above">{t('savedPending')}</Pill></li>)}
        {counts.map((c) => {
          const ic = inds.find((i) => i.week_start === c.week_start && i.illness === 'cough_cold'), id = inds.find((i) => i.week_start === c.week_start && i.illness === 'diarrhoea')
          return (<li key={c.id} className="row"><b style={{ minWidth: 110 }}>{weekLabel(c.week_start, t.lang)}</b>
            {ic && <span>{t('ill.cough_cold')}: {t.num(ic.x)}/{t.num(ic.n)} <Pill s={ic.status}>{t.num(pct(ic.prop))}</Pill></span>}
            {id && <span>{t('ill.diarrhoea')}: {t.num(id.x)}/{t.num(id.n)} <Pill s={id.status}>{t.num(pct(id.prop))}</Pill></span>}
            <span className="mut small">{c.released_at ? t('chk.' + c.check_status) : t('chk.pending')}</span>
            {cards[c.week_start] && <Btn onClick={() => setShowCard({ payload: cards[c.week_start].payload })}>{t('printCard')}</Btn>}
          </li>)
        })}
      </ul>
    </Card>
  </>)
}

function Dhis2({ cornerId }) {
  const s = useStore(); const t = useT()
  const today = s.cache.today || localToday()
  const m = prevMonth(today)
  const have = s.cache.tables.monthly_dhis2?.[`${cornerId}|${m}`] || s.outbox.find((x) => x.fn === 'aw_enter_dhis2' && x.p.month === m && x.p.corner_id === cornerId)
  const [pn, setPn] = useState(''); const [cc, setCc] = useState('')
  if (have) return <Card title={t('dhis2Title', { m: monthLabel(m, t.lang) })}><Note kind="ok">{t('dhis2Saved', { m: monthLabel(m, t.lang) })}</Note></Card>
  return (<Card title={t('dhis2Title', { m: monthLabel(m, t.lang) })}>
    <p className="mut small">{t('dhis2Help')}</p>
    <div className="grid2"><Field label={t('dhis2Pneu')}><input inputMode="numeric" value={pn} onChange={(e) => setPn(e.target.value.replace(/\D/g, ''))} /></Field>
      <Field label={t('dhis2Cough')}><input inputMode="numeric" value={cc} onChange={(e) => setCc(e.target.value.replace(/\D/g, ''))} /></Field></div>
    <Btn kind="pri" disabled={pn === '' || cc === ''} onClick={() => enqueue('aw_enter_dhis2', { corner_id: cornerId, month: m, pneumonia: Number(pn), cough_cold: Number(cc) })}>{t('save')}</Btn>
  </Card>)
}

// ---------------- second checker ----------------
function CheckerHome() {
  const s = useStore(); const t = useT()
  const me = s.cache.me
  const checks = byId(rows(s, 'checks'), 'count_id')
  const sent = new Set(s.outbox.filter((m) => m.fn === 'aw_submit_check').map((m) => m.p.count_id))
  const picks = rows(s, 'picks').filter((p) => p.corner_id === me.corner_id)
  const counts = rows(s, 'counts').filter((c) => c.corner_id === me.corner_id).sort((a, b) => b.week_start.localeCompare(a.week_start))
  const waiting = counts.filter((c) => !checks[c.id] && !sent.has(c.id) && picks.some((p) => p.count_id === c.id))
  const [open, setOpen] = useState(null)
  if (open) return <CheckForm count={open} picks={picks.filter((p) => p.count_id === open.id).sort((a, b) => a.ref.localeCompare(b.ref, undefined, { numeric: true }))} onDone={() => setOpen(null)} />
  return (<>
    <Card title={t('toCheck')}>
      <p className="mut">{t('checkHelp')}</p>
      {!waiting.length && <Empty>{t('nothingYet')}</Empty>}
      <ul className="list">{waiting.map((c) => <li key={c.id} className="row"><b>{weekLabel(c.week_start, t.lang)}</b>
        {c.no_checker_today && <Pill s="above">{t('notDoubleChecked')}</Pill>}<Btn kind="pri" onClick={() => setOpen(c)}>{t('next')}</Btn></li>)}</ul>
      {[...sent].length > 0 && <Note>{t('savedPending')}</Note>}
    </Card>
    <Differences />
    <Card title={t('history')}>
      <ul className="list">{counts.filter((c) => checks[c.id]).map((c) => <li key={c.id}><b>{weekLabel(c.week_start, t.lang)}</b> · {t('checkResult', { m: checks[c.id].matches, n: checks[c.id].matches + checks[c.id].differs })} · <span className="mut">{t('chk.' + c.check_status)}</span></li>)}</ul>
    </Card>
  </>)
}

function CheckForm({ count, picks, onDone }) {
  const t = useT()
  const [ans, setAns] = useState({})
  const ready = picks.every((p) => ans[p.id]?.illness && (ans[p.id].illness === 'other' || ans[p.id].medicine))
  const set = (id, k, v) => setAns((a) => ({ ...a, [id]: { ...a[id], [k]: v } }))
  return (<Card title={`${t('toCheck')}: ${weekLabel(count.week_start, t.lang)}`}>
    <p className="mut">{t('checkHelp')}</p>
    {picks.map((p) => (<div key={p.id} style={{ borderTop: '1px solid var(--line)', paddingTop: 8 }}>
      <div className="rowhead">{t('serialShort')} {t.num(p.ref)}</div>
      <Choices value={ans[p.id]?.illness} onChange={(v) => set(p.id, 'illness', v)} options={['cough_cold', 'diarrhoea', 'other'].map((i) => ({ value: i, label: t('ill.' + i) }))} />
      {ans[p.id]?.illness && ans[p.id].illness !== 'other' && <Choices value={ans[p.id]?.medicine} onChange={(v) => set(p.id, 'medicine', v)} options={MEDICINES.map((m) => ({ value: m, label: t('med.' + m) }))} />}
    </div>))}
    <div className="row"><Btn onClick={onDone}>{t('back')}</Btn>
      <Btn kind="pri" disabled={!ready} onClick={async () => {
        await enqueue('aw_submit_check', { id: uuid(), count_id: count.id, answers: picks.map((p) => ({ pick_id: p.id, illness: ans[p.id].illness, medicine: ans[p.id].illness === 'other' ? 'none' : ans[p.id].medicine })) })
        onDone()
      }}>{t('submitCheck')}</Btn></div>
  </Card>)
}

// ---------------- differences: counter, checker or UH&FPO agree the right entry ----------------
export function Differences({ cornerFilter }) {
  const s = useStore(); const t = useT()
  const sent = new Set(s.outbox.filter((m) => m.fn === 'aw_resolve_difference').map((m) => m.p.answer_id))
  const list = rows(s, 'check_answers').filter((a) => !a.match && !a.resolved && !sent.has(a.id) && (!cornerFilter || cornerFilter(a.corner_id)))
    .sort((a, b) => a.week_start.localeCompare(b.week_start))
  if (!list.length) return null
  const ans = (ill, med) => ill === 'other' ? t('ill.other') : `${t('ill.' + ill)} · ${t('med.' + med)}`
  return (<Card title={t('differences')}>
    <p className="mut">{t('diffHelp')}</p>
    <ul className="list">{list.map((a) => (<li key={a.id}>
      <div><b>{t('serialShort')} {t.num(a.ref)}</b> · {weekLabel(a.week_start, t.lang)}</div>
      <div className="small">{t('counterSaid')}: {ans(a.counter_illness, a.counter_medicine)}</div>
      <div className="small">{t('checkerSaid')}: {ans(a.illness, a.medicine)}</div>
      <div className="row" style={{ marginTop: 6 }}>
        <Btn onClick={() => enqueue('aw_resolve_difference', { answer_id: a.id, final_illness: a.counter_illness, final_medicine: a.counter_medicine })}>{t('agreeCounter')}</Btn>
        <Btn onClick={() => enqueue('aw_resolve_difference', { answer_id: a.id, final_illness: a.illness, final_medicine: a.medicine })}>{t('agreeChecker')}</Btn>
      </div></li>))}</ul>
  </Card>)
}

// ---------------- UH&FPO: weekly counts of his corners ----------------
function UhfpoCounts() {
  const s = useStore(); const t = useT()
  const corners = byId(rows(s, 'corners'))
  const counts = rows(s, 'counts').sort((a, b) => b.week_start.localeCompare(a.week_start) || cornerName(corners[a.corner_id], 'en').localeCompare(cornerName(corners[b.corner_id], 'en')))
  const checks = byId(rows(s, 'checks'), 'count_id')
  const q = byId(rows(s, 'weekly_quality').map((r) => ({ ...r, k: r.corner_id + r.week_start })), 'k')
  const conflicts = rows(s, 'sync_conflicts').filter((c) => !c.resolved)
  return (<>
    <Differences />
    {conflicts.length > 0 && <Card title={t('conflict')}><ul className="list">{conflicts.map((c) => <li key={c.id}>{cornerName(corners[c.corner_id], t.lang)} · {t('conf.' + c.reason)} <span className="mut small">{c.created_at.slice(0, 10)}</span></li>)}</ul></Card>}
    <Card title={t('counts')}>
      <div className="scroll"><table><thead><tr><th>{t('week')}</th><th>{t('corner')}</th><th>{t('dcAgree')}</th><th>{t('notWritten')}</th><th>{t('syrup').split('(')[0]}</th></tr></thead>
        <tbody>{counts.slice(0, 60).map((c) => { const ch = checks[c.id], qq = q[c.corner_id + c.week_start]
          return (<tr key={c.id}><td>{weekLabel(c.week_start, t.lang)}</td><td>{cornerName(corners[c.corner_id], t.lang)}</td>
            <td>{ch ? t('checkResult', { m: ch.matches, n: ch.matches + ch.differs }) : <Pill s="above">{c.no_checker_today ? t('notDoubleChecked') : t('chk.pending')}</Pill>} <span className="mut small">{t('chk.' + c.check_status)}</span></td>
            <td>{qq ? <Pill s={qq.blank_share > 0.2 ? 'red' : 'within'}>{t.num(qq.not_written)}/{t.num(qq.n_counted)}</Pill> : '–'}</td>
            <td>{c.syrup_bottles == null ? '–' : t.num(c.syrup_bottles)}</td></tr>)
        })}</tbody></table></div>
    </Card>
  </>)
}
