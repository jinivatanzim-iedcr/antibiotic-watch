// Supervision: the task list, the visit form (parent check, blind recount, dispensary book) and the visit log.
import React, { useState } from 'react'
import { useStore, rows, enqueue } from '../../store/store.js'
import { useT } from '../../i18n.js'
import { uuid } from '../../store/crypto.js'
import { Btn, Card, Choices, Field, Note, Pill, Empty } from '../../ui/kit.jsx'
import { MEDICINES, dateLabel, weekLabel, pct, localToday, addDays, monthLabel } from '../../engine/calc.js'
import { byId, cornerName } from '../../select.js'

const RESULTS = ['real_prescribing', 'recording', 'wrong_data', 'nothing_found']
const REASONS = ['parent_pressure', 'breaths_not_counted', 'training_gap', 'blood_not_asked', 'stock_out', 'register_error', 'other']

export default function Visits() {           // the supervisor's (medical officer's) whole module
  const [task, setTask] = useState(null)
  if (task) return <VisitForm task={task} onDone={() => setTask(null)} />
  return (<><TaskList onStart={setTask} /><VisitLog /></>)
}

export function TaskList({ onStart }) {
  const s = useStore(); const t = useT()
  const me = s.cache.me
  const today = s.cache.today || localToday()
  const corners = byId(rows(s, 'corners'))
  const people = rows(s, 'profiles').filter((p) => p.active && (p.role === 'supervisor' || p.user_id === me.user_id))
  const names = byId(rows(s, 'profiles'), 'user_id')
  const pendingVisit = new Set(s.outbox.filter((m) => m.fn === 'aw_save_visit').map((m) => m.p.task_id))
  const pendingAssign = Object.fromEntries(s.outbox.filter((m) => m.fn === 'aw_assign_task').map((m) => [m.p.task_id, m.p.assignee_id]))
  const tasks = rows(s, 'tasks').filter((x) => x.status === 'open').sort((a, b) => a.due_date.localeCompare(b.due_date))
  return (<Card title={t('tasks')}>
    {!tasks.length && <Empty>{t('nothingYet')}</Empty>}
    <ul className="list">{tasks.map((x) => {
      const overdue = x.due_date < today, assignee = pendingAssign[x.id] || x.assigned_to
      return (<li key={x.id}>
        <div className="row"><b>{cornerName(corners[x.corner_id], t.lang)}</b> · {t('task.' + x.kind)}{x.illness && x.kind !== 'pneumonia_share' ? ` (${t('ill.' + x.illness)})` : ''}
          <Pill s={overdue ? 'red' : 'info'}>{overdue ? t('overdue') + ' · ' : ''}{t('due', { d: dateLabel(x.due_date, t.lang) })}</Pill></div>
        <div className="small mut">{t('task.' + x.kind + '.why')}{x.kind === 'pneumonia_share' && x.month ? ` (${monthLabel(x.month, t.lang)})` : ''}</div>
        {pendingVisit.has(x.id) ? <Pill s="above">{t('savedPending')}</Pill> : (<div className="row" style={{ marginTop: 6 }}>
          {me.role === 'uhfpo' && (<label className="row small">{t('assign')}:
            <select value={assignee || ''} onChange={(e) => e.target.value && enqueue('aw_assign_task', { task_id: x.id, assignee_id: e.target.value })}>
              <option value="">–</option>{people.map((p) => <option key={p.user_id} value={p.user_id}>{p.user_id === me.user_id ? t('me') : p.full_name || p.email}</option>)}
            </select></label>)}
          {me.role !== 'uhfpo' && assignee && <span className="small">{t('assignedTo', { n: names[assignee]?.full_name || '' })}</span>}
          {(me.role === 'supervisor' || !assignee || assignee === me.user_id) && <Btn kind="pri" onClick={() => onStart(x)}>{t('startVisit')}</Btn>}
        </div>)}
      </li>)
    })}</ul>
  </Card>)
}

function Answer({ value, onChange, withOther = true }) {
  const t = useT()
  return (<>
    <Choices value={value?.illness} onChange={(v) => onChange({ ...value, illness: v })}
      options={(withOther ? ['cough_cold', 'diarrhoea', 'other'] : ['cough_cold', 'diarrhoea']).map((i) => ({ value: i, label: t('ill.' + i) }))} />
    {value?.illness && value.illness !== 'other' && <Choices value={value?.medicine} onChange={(v) => onChange({ ...value, medicine: v })} options={MEDICINES.map((m) => ({ value: m, label: t('med.' + m) }))} />}
  </>)
}
const complete = (a) => a?.illness && (a.illness === 'other' || a.medicine)

export function VisitForm({ task, onDone }) {
  const s = useStore(); const t = useT()
  const today = s.cache.today || localToday()
  const corner = s.cache.tables.corners?.[task.corner_id]
  const [date, setDate] = useState(today)
  const [parents, setParents] = useState([{}, {}, {}, {}, {}])
  const [recount, setRecount] = useState({})
  const [syrup, setSyrup] = useState({ bottles: '', register: '' })
  const [result, setResult] = useState(null)
  const [reason, setReason] = useState(null)
  const [action, setAction] = useState('')
  const inds = rows(s, 'indicators').filter((i) => i.corner_id === task.corner_id).sort((a, b) => a.week_start.localeCompare(b.week_start))
  const weeks = [...new Set(inds.map((i) => i.week_start))].slice(-8)
  // the hidden serial numbers from the latest count before the visit
  const rc = rows(s, 'counts').filter((c) => c.corner_id === task.corner_id && c.released_at && addDays(c.week_start, 7) <= date).sort((a, b) => b.week_start.localeCompare(a.week_start))[0]
  const hidden = rc ? rows(s, 'picks').filter((p) => p.count_id === rc.id && p.assigned_to === 'supervisor').sort((a, b) => a.ref.localeCompare(b.ref, undefined, { numeric: true })) : []
  const setParent = (k, patch) => setParents((ps) => ps.map((p, i) => (i === k ? { ...p, ...patch } : p)))
  const parentDone = parents.filter((p) => complete(p.packet) && complete(p.register) && p.ref)
  const recountDone = hidden.every((h) => complete(recount[h.id]))
  const canSave = result && date && date <= today && recountDone
  const save = async () => {
    await enqueue('aw_save_visit', {
      id: uuid(), task_id: task.id, visit_date: date,
      parent_checks: parentDone.map((p) => ({ illness: p.packet.illness, medicine: p.packet.illness === 'other' ? 'none' : p.packet.medicine, ref: p.ref,
        register_illness: p.register.illness, register_medicine: p.register.illness === 'other' ? 'none' : p.register.medicine })),
      recount: hidden.map((h) => ({ pick_id: h.id, illness: recount[h.id].illness, medicine: recount[h.id].illness === 'other' ? 'none' : recount[h.id].medicine })),
      syrup_check: syrup.bottles !== '' ? { bottles: Number(syrup.bottles), register_abx: syrup.register === '' ? null : Number(syrup.register) } : null,
      result, reason, action_text: action
    })
    onDone()
  }
  return (<>
    <Card title={`${cornerName(corner, t.lang)} · ${t('task.' + task.kind)}`} right={<Btn onClick={onDone}>{t('back')}</Btn>}>
      <Field label={t('visitDate')}><input type="date" value={date} max={today} onChange={(e) => setDate(e.target.value)} /></Field>
      <h3>{t('whyVisit')}</h3><p>{t('task.' + task.kind + '.why')} <Pill s="info">{t('due', { d: dateLabel(task.due_date, t.lang) })}</Pill></p>
      <h3>{t('lastWeeks')}</h3>
      <div className="scroll"><table className="heat"><thead><tr><th />{weeks.map((w) => <th key={w} className="small">{weekLabel(w, t.lang)}</th>)}</tr></thead>
        <tbody>{['cough_cold', 'diarrhoea'].map((ill) => (<tr key={ill}><th>{t('ill.' + ill)}</th>{weeks.map((w) => { const i = inds.find((x) => x.week_start === w && x.illness === ill)
          return <td key={w} className={`cell ${i?.status || 'none'}`} title={i ? `${i.x}/${i.n}` : ''}>{i ? t.num(pct(i.prop)) : '–'}</td> })}</tr>))}</tbody></table></div>
    </Card>
    <Card title={t('parentCheck')}>
      <p className="mut small">{t('parentHelp')}</p>
      {parents.map((p, k) => {
        const m = complete(p.packet) && complete(p.register) ? p.packet.illness === p.register.illness && (p.packet.illness === 'other' || p.packet.medicine === p.register.medicine) : null
        return (<details key={k} style={{ borderTop: '1px solid var(--line)', padding: '8px 0' }} open={k === 0}>
          <summary><b>{t('parentK', { k: k + 1 })}</b> {m === true && <Pill s="within">{t('match')}</Pill>}{m === false && <Pill s="red">{t('differs')}</Pill>}</summary>
          <h3>{t('fromPacket')}</h3><Answer value={p.packet} onChange={(v) => setParent(k, { packet: v })} />
          <h3>{t('fromRegister')}</h3>
          <Field label={t('typeSerial')}><input inputMode="numeric" value={p.ref || ''} onChange={(e) => setParent(k, { ref: e.target.value.replace(/[^\d#\- ]/g, '') })} /></Field>
          <Answer value={p.register} onChange={(v) => setParent(k, { register: v })} />
        </details>)
      })}
    </Card>
    <Card title={t('recount')}>
      {!rc ? <Empty>{t('noRecount')}</Empty> : <p className="mut small">{t('recountHelp', { w: weekLabel(rc.week_start, t.lang) })}</p>}
      {hidden.map((h) => (<div key={h.id} style={{ borderTop: '1px solid var(--line)', paddingTop: 8 }}>
        <div className="rowhead">{t('serialShort')} {t.num(h.ref)}</div>
        <Answer value={recount[h.id]} onChange={(v) => setRecount((r) => ({ ...r, [h.id]: v }))} /></div>))}
    </Card>
    <Card title={t('dispensary')}>
      <div className="grid2"><Field label={t('bottles')}><input inputMode="numeric" value={syrup.bottles} onChange={(e) => setSyrup({ ...syrup, bottles: e.target.value.replace(/\D/g, '') })} /></Field>
        <Field label={t('registerAbx')}><input inputMode="numeric" value={syrup.register} onChange={(e) => setSyrup({ ...syrup, register: e.target.value.replace(/\D/g, '') })} /></Field></div>
    </Card>
    <Card title={t('result')}>
      <Choices value={result} onChange={setResult} options={RESULTS.map((r) => ({ value: r, label: t('res.' + r) }))} />
      {result === 'wrong_data' && <Note kind="warn">{t('wrongDataNote')}</Note>}
      <h3>{t('reason')}</h3>
      <Choices value={reason} onChange={setReason} options={REASONS.map((r) => ({ value: r, label: t('why.' + r) }))} />
      <Field label={t('agreedAction')}><textarea rows={3} maxLength={600} value={action} onChange={(e) => setAction(e.target.value)} /></Field>
      <Btn kind="pri" disabled={!canSave} onClick={save}>{t('saveVisit')}</Btn>
    </Card>
  </>)
}

export function VisitLog() {
  const s = useStore(); const t = useT()
  const corners = byId(rows(s, 'corners')), tasks = byId(rows(s, 'tasks')), names = byId(rows(s, 'profiles'), 'user_id')
  const visits = rows(s, 'visits').sort((a, b) => b.visit_date.localeCompare(a.visit_date))
  return (<Card title={t('visitLog')}>
    {!visits.length && <Empty>{t('nothingYet')}</Empty>}
    <div className="scroll"><table><tbody>{visits.map((v) => (<tr key={v.id}>
      <td>{dateLabel(v.visit_date, t.lang)}<div className="small"><Pill s={v.on_time ? 'within' : 'red'}>{v.on_time ? t('onTime') : t('late')}</Pill></div></td>
      <td><b>{cornerName(corners[v.corner_id], t.lang)}</b><div className="small">{tasks[v.task_id] ? t('task.' + tasks[v.task_id].kind) : ''}</div><div className="small mut">{names[v.visitor_id]?.full_name || ''}</div></td>
      <td className="small">{t('parentsMatched', { m: v.parent_matches, n: v.parent_total })}<br />{t('recountMatched', { m: v.recount_matches, n: v.recount_total })}</td>
      <td><b>{t('res.' + v.result)}</b>{v.reason && <div className="small">{t('why.' + v.reason)}</div>}{v.action_text && <div className="small mut">{v.action_text}</div>}</td>
    </tr>))}</tbody></table></div>
  </Card>)
}
