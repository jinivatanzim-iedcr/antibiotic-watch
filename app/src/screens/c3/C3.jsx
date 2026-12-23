// Component 3: the UH&FPO sees his own upazila; the civil surgeon sees the whole district. Corners are never ranked.
import React, { useMemo, useState } from 'react'
import { useStore, rows } from '../../store/store.js'
import { useT } from '../../i18n.js'
import { Card, Choices, Field, Note, Pill, Empty } from '../../ui/kit.jsx'
import { redLine, weekLabel, dateLabel, monthLabel, pct, localToday } from '../../engine/calc.js'
import { byId, cornerName } from '../../select.js'

export default function C3() {
  const s = useStore(); const t = useT()
  const me = s.cache.me
  const today = s.cache.today || localToday()
  const [ill, setIll] = useState('cough_cold')
  const [upz, setUpz] = useState('')
  const [cid, setCid] = useState('')
  const [span, setSpan] = useState(8)
  const upazilas = rows(s, 'upazilas').sort((a, b) => a.name_en.localeCompare(b.name_en))
  const allCorners = rows(s, 'corners').filter((c) => c.active).sort((a, b) => a.name_en.localeCompare(b.name_en))
  const corners = allCorners.filter((c) => (!upz || c.upazila_id === upz) && (!cid || c.id === cid))
  const inScope = new Set(corners.map((c) => c.id))
  const inds = rows(s, 'indicators').filter((i) => inScope.has(i.corner_id))
  const weeksAll = [...new Set(rows(s, 'indicators').map((i) => i.week_start))].sort()
  const weeks = weeksAll.slice(-span)
  const [fw, setFw] = useState(null)
  const funnelWeek = fw || weeksAll[weeksAll.length - 1]
  const base = rows(s, 'baselines').find((b) => b.illness === ill)
  const flags = rows(s, 'flags').filter((f) => inScope.has(f.corner_id))
  const byCorner = byId(allCorners)
  return (<>
    <Note kind="ok">{t('imciBanner')}</Note>
    <Card>
      <div className="grid2">
        <div><b>{t('illness')}</b><Choices value={ill} onChange={setIll} options={['cough_cold', 'diarrhoea'].map((i) => ({ value: i, label: t('ill.' + i) }))} /></div>
        <div>
          {me.role === 'civil_surgeon' && <Field label={t('upazila')}><select value={upz} onChange={(e) => { setUpz(e.target.value); setCid('') }}>
            <option value="">{t('allUpazilas')}</option>{upazilas.map((u) => <option key={u.id} value={u.id}>{t.lang === 'bn' ? u.name_bn || u.name_en : u.name_en}</option>)}</select></Field>}
          <Field label={t('corner')}><select value={cid} onChange={(e) => setCid(e.target.value)}>
            <option value="">{t('allCorners')}</option>{allCorners.filter((c) => !upz || c.upazila_id === upz).map((c) => <option key={c.id} value={c.id}>{cornerName(c, t.lang)}</option>)}</select></Field>
          <Field label={t('weeksShown')}><select value={span} onChange={(e) => setSpan(Number(e.target.value))}><option value={8}>8</option><option value={16}>16</option><option value={26}>26</option></select></Field>
        </div>
      </div>
    </Card>
    <Heatmap t={t} corners={corners} weeks={weeks} inds={inds.filter((i) => i.illness === ill)} flags={flags.filter((f) => f.illness === ill)} />
    <Funnel t={t} week={funnelWeek} weeks={weeksAll} setWeek={setFw} base={base} corners={corners} inds={inds.filter((i) => i.illness === ill)} />
    <div className="grid2">
      <FlagsCard t={t} flags={flags} byCorner={byCorner} />
      <OverdueCard t={t} tasks={rows(s, 'tasks').filter((x) => inScope.has(x.corner_id) && x.status === 'open' && x.due_date < today)} byCorner={byCorner} />
    </div>
    <Safety t={t} s={s} inScope={inScope} week={funnelWeek} byCorner={byCorner} />
    <Monthly t={t} s={s} inScope={inScope} byCorner={byCorner} />
  </>)
}

function Heatmap({ t, corners, weeks, inds, flags }) {
  const at = useMemo(() => Object.fromEntries(inds.map((i) => [i.corner_id + i.week_start, i])), [inds])
  if (!weeks.length) return <Card title={t('heatmap')}><Empty>{t('nothingYet')}</Empty></Card>
  return (<Card title={t('heatmap')}>
    <p className="mut small">{t('heatHelp')}</p>
    <div className="scroll"><table className="heat"><thead><tr><th>{t('corner')}</th>{weeks.map((w) => <th key={w} className="small">{weekLabel(w, t.lang)}</th>)}</tr></thead>
      <tbody>{corners.map((c) => {
        const open = flags.find((f) => f.corner_id === c.id && f.status === 'open')
        return (<tr key={c.id}><th>{cornerName(c, t.lang)} {open && <span className="flagmark" title={t('flag.open')}>⚑</span>}</th>
          {weeks.map((w) => { const i = at[c.id + w]
            const tip = i ? `${i.x}/${i.n} · ${t('limit')} ${pct(i.limit_line)} · ${t('ci', { a: pct(i.ci_low), b: pct(i.ci_high) })}` : t('st.none')
            return <td key={w} className={`cell ${i?.status || 'none'}`} title={tip} aria-label={`${cornerName(c, t.lang)} ${weekLabel(w, t.lang)}: ${i ? pct(i.prop) : '–'} ${t('st.' + (i?.status || 'none'))}`}>{i ? t.num(pct(i.prop)) : '–'}</td> })}</tr>)
      })}</tbody></table></div>
    <div className="row small" style={{ marginTop: 8 }}>{['within', 'above', 'red', 'baseline', 'none'].map((k) => <Pill key={k} s={k}>{t('st.' + k)}</Pill>)}</div>
  </Card>)
}

function Funnel({ t, week, weeks, setWeek, base, corners, inds }) {
  const [all, setAll] = useState(false)
  const p = base ? Number(base.p) : null
  const names = byId(corners)
  const pts = inds.filter((i) => names[i.corner_id] && i.n > 0 && (all || i.week_start === week))
  const W = 640, H = 340, L = 52, R = 16, T = 14, B = 44
  const xmax = Math.max(32, ...pts.map((d) => d.n + 2)), ymax = Math.min(1, Math.max(0.6, ...pts.map((d) => Number(d.prop) + 0.08)))
  const X = (n) => L + (n / xmax) * (W - L - R), Y = (v) => T + (1 - v / ymax) * (H - T - B)
  const curve = p != null ? Array.from({ length: Math.ceil((xmax - 3) * 2) + 1 }, (_, k) => 3 + k / 2).map((n) => `${X(n).toFixed(1)},${Y(Math.min(ymax, redLine(p, n))).toFixed(1)}`).join(' ') : ''
  const sel = pts.filter((d) => d.week_start === week)
  return (<Card title={`${t('funnel')} · ${weekLabel(week || '2000-01-01', t.lang)}`}>
    <p className="mut small">{t('funnelHelp')}</p>
    <div className="row"><label className="small">{t('week')} <select value={week} onChange={(e) => setWeek(e.target.value)}>{[...weeks].reverse().map((w) => <option key={w} value={w}>{weekLabel(w, t.lang)}</option>)}</select></label>
      <label className="row small"><input type="checkbox" checked={all} onChange={(e) => setAll(e.target.checked)} /> {t('allWeeks')}</label></div>
    {p == null && <Note kind="warn">{t('st.baseline')}</Note>}
    <svg viewBox={`0 0 ${W} ${H}`} role="img" aria-label={t('funnel')} style={{ width: '100%', maxWidth: 760, display: 'block', margin: '8px 0' }}>
      {Array.from({ length: Math.floor(ymax * 10) + 1 }, (_, k) => k / 10).map((v) => (<g key={v}><line x1={L} x2={W - R} y1={Y(v)} y2={Y(v)} stroke="#e3e8ec" />
        <text x={L - 6} y={Y(v) + 4} fontSize="11" textAnchor="end" fill="currentColor">{t.num(Math.round(v * 100) + '%')}</text></g>))}
      {Array.from({ length: Math.floor(xmax / 5) + 1 }, (_, k) => k * 5).map((n) => <text key={n} x={X(n)} y={H - B + 16} fontSize="11" textAnchor="middle" fill="currentColor">{t.num(n)}</text>)}
      <text x={(L + W - R) / 2} y={H - 6} fontSize="12" textAnchor="middle" fill="currentColor">{t('axisN')}</text>
      <text transform={`translate(13 ${(T + H - B) / 2}) rotate(-90)`} fontSize="12" textAnchor="middle" fill="currentColor">{t('axisP')}</text>
      {p != null && <line x1={L} x2={W - R} y1={Y(p)} y2={Y(p)} stroke="#5b6673" strokeDasharray="6 5" />}
      {p != null && <polyline points={curve} fill="none" stroke="#b42323" strokeWidth="2.5" />}
      {pts.filter((d) => d.week_start !== week).map((d, k) => <circle key={'o' + k} cx={X(d.n)} cy={Y(Number(d.prop))} r="4" fill="#9aa3ab" opacity="0.35" />)}
      {sel.map((d) => { const col = d.status === 'red' ? '#b42323' : d.status === 'above' ? '#c2610c' : d.status === 'within' ? '#1f7a4d' : '#6b7280'
        return (<g key={d.corner_id}><circle cx={X(d.n)} cy={Y(Number(d.prop))} r="7" fill={col} stroke="#fff" strokeWidth="1.5" />
          {(d.status === 'red' || d.status === 'above') && <text x={X(d.n) + 10} y={Y(Number(d.prop)) + 4} fontSize="12" fill={col} fontWeight="700">{cornerName(names[d.corner_id], t.lang)}</text>}</g>) })}
    </svg>
    <div className="row small"><span>– – {t('districtAvg', { p: p != null ? pct(p) : '–' })}</span><span style={{ color: '#b42323' }}>━ {t('redLine')}</span></div>
    <div className="scroll"><table><thead><tr><th>{t('corner')}</th><th>n</th><th>%</th><th>{t('limit')}</th><th>95% CI</th><th /></tr></thead>
      <tbody>{sel.sort((a, b) => cornerName(names[a.corner_id], 'en').localeCompare(cornerName(names[b.corner_id], 'en'))).map((d) => (<tr key={d.corner_id}>
        <td>{cornerName(names[d.corner_id], t.lang)}</td><td>{t.num(d.x)}/{t.num(d.n)}</td><td>{t.num(pct(d.prop))}</td><td>{t.num(pct(d.limit_line))}</td>
        <td>{t.num(pct(d.ci_low))}–{t.num(pct(d.ci_high))}</td><td><Pill s={d.status}>{t('st.' + d.status)}</Pill></td></tr>))}</tbody></table></div>
  </Card>)
}

function FlagsCard({ t, flags, byCorner }) {
  const open = flags.filter((f) => f.status === 'open')
  return (<Card title={t('openFlags')}>{!open.length ? <Empty>{t('nothingYet')}</Empty> : (<ul className="list">{open.map((f) => (<li key={f.id}>
    <b>{cornerName(byCorner[f.corner_id], t.lang)}</b> · {f.kind === 'recording' ? t('flag.recording') : t('ill.' + f.illness)}
    <div className="small mut">{weekLabel(f.opened_week, t.lang)}{f.confirmed ? ` · ${t('confirmed')}` : ''}</div></li>))}</ul>)}</Card>)
}
function OverdueCard({ t, tasks, byCorner }) {
  return (<Card title={t('overdueTasks')}>{!tasks.length ? <Empty>{t('noOverdue')}</Empty> : (<ul className="list">{tasks.sort((a, b) => a.due_date.localeCompare(b.due_date)).map((x) => (<li key={x.id}>
    <b>{cornerName(byCorner[x.corner_id], t.lang)}</b> · {t('task.' + x.kind)} <Pill s="red">{t('overdue')} · {t('due', { d: dateLabel(x.due_date, t.lang) })}</Pill></li>))}</ul>)}</Card>)
}

const ratio = (a, b) => (b ? a / b : null)
function Safety({ t, s, inScope, week, byCorner }) {
  const q = rows(s, 'weekly_quality').filter((r) => inScope.has(r.corner_id) && r.week_start === week)
  const sum = (arr, k) => arr.reduce((a, r) => a + (Number(r[k]) || 0), 0)
  const summ = (s.cache.summary || []).filter((r) => inScope.has(r.corner_id))
  const lastMonth = summ.map((r) => r.month).sort().slice(-1)[0]
  const m = summ.filter((r) => r.month === lastMonth)
  const pn = m.map((r) => r.pneumonia_prev_month).filter(Boolean)
  const pnShare = ratio(pn.reduce((a, r) => a + r.pneumonia, 0), pn.reduce((a, r) => a + r.pneumonia + r.cough_cold, 0))
  const alarms = pn.filter((r) => r.alarm)
  const K = ({ label, v, sub, bad }) => <div className="kpi"><span className="mut small">{label}</span><b style={{ color: bad ? 'var(--r)' : undefined }}>{v}</b><span className="small mut">{sub}</span></div>
  return (<Card title={t('safety')}>
    <div className="tiles">
      <K label={t('pneuAmox')} v={`${t.num(sum(q, 'pneu_amox'))}/${t.num(sum(q, 'pneu_n'))}`} sub={week ? weekLabel(week, t.lang) : ''} />
      <K label={t('pneuShare')} v={t.num(pct(pnShare))} bad={alarms.length > 0}
        sub={alarms.length ? `${t('alarm')}: ${alarms.map((a) => cornerName(byCorner[m.find((r) => r.pneumonia_prev_month === a)?.corner_id], t.lang)).join(', ')}` : pn[0] ? monthLabel(pn[0].month, t.lang) : ''} />
      <K label={t('accessShare')} v={t.num(pct(ratio(m.reduce((a, r) => a + r.abx_access, 0), m.reduce((a, r) => a + r.abx_total, 0))))} sub={lastMonth ? monthLabel(lastMonth, t.lang) : ''} />
      <K label={t('notWritten')} v={`${t.num(sum(q, 'not_written'))}/${t.num(sum(q, 'n_counted'))}`} bad={q.some((r) => r.blank_share > 0.2)} sub={week ? weekLabel(week, t.lang) : ''} />
      <K label={t('dcAgree')} v={t.num(pct(ratio(m.reduce((a, r) => a + r.dc_matches, 0), m.reduce((a, r) => a + r.dc_total, 0))))} sub={lastMonth ? monthLabel(lastMonth, t.lang) : ''} />
    </div>
  </Card>)
}

function Monthly({ t, s, inScope, byCorner }) {
  const summ = (s.cache.summary || []).filter((r) => inScope.has(r.corner_id))
  const months = [...new Set(summ.map((r) => r.month))].sort().reverse()
  const [m, setM] = useState(null)
  const month = m || months[0]
  const list = summ.filter((r) => r.month === month).sort((a, b) => byCorner[a.corner_id]?.name_en.localeCompare(byCorner[b.corner_id]?.name_en))
  if (!months.length) return null
  const f = (a, b) => (b ? `${t.num(a)}/${t.num(b)}` : '–')
  return (<Card title={t('monthly')} right={<select value={month} onChange={(e) => setM(e.target.value)}>{months.map((x) => <option key={x} value={x}>{monthLabel(x, t.lang)}</option>)}</select>}>
    <div className="scroll"><table><thead><tr><th>{t('corner')}</th><th>{t('ms.visits')}</th><th>{t('ms.unannounced')}</th><th>{t('ms.parent')}</th><th>{t('ms.recount')}</th>
      <th>{t('ms.dc')}</th><th>{t('ms.flags')}</th><th>{t('ms.pneu')}</th><th>{t('ms.access')}</th><th>{t('ms.nw')}</th><th>{t('ms.wrong')}</th></tr></thead>
      <tbody>{list.map((r) => (<tr key={r.corner_id}>
        <td><b>{cornerName(byCorner[r.corner_id], t.lang)}</b></td>
        <td>{t.num(r.visits_due)} / {t.num(r.visits_on_time)}{r.overdue > 0 && <div><Pill s="red">{t('overdue')} {t.num(r.overdue)}</Pill></div>}</td>
        <td>{r.unannounced_done ? '✓' : r.unannounced_done === false ? '✗' : '–'}</td>
        <td>{f(r.parent_matches, r.parent_total)}</td><td>{f(r.recount_matches, r.recount_total)}</td><td>{f(r.dc_matches, r.dc_total)}</td>
        <td>{t.num(r.flags_opened)} / {t.num(r.flags_closed)} / {t.num(r.flags_confirmed)}</td>
        <td>{r.pneumonia_prev_month ? <>{t.num(pct(r.pneumonia_prev_month.share))}{r.pneumonia_prev_month.alarm && <Pill s="red">{t('alarm')}</Pill>}{r.pneumonia_prev_month.line != null && <div className="small mut">{t('limit')} {t.num(pct(r.pneumonia_prev_month.line))}</div>}</> : '–'}</td>
        <td>{t.num(pct(ratio(r.abx_access, r.abx_total)))}</td><td>{f(r.not_written, r.n_counted)}</td>
        <td>{t.num(r.wrong_data_to_date)}{r.wrong_data_to_date >= 2 && <div><Pill s="red">{t('repeatCS')}</Pill></div>}</td>
      </tr>))}</tbody></table></div>
  </Card>)
}
