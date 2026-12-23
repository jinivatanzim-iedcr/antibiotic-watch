// The Saturday count, row by row down the IMCI register. Saved (encrypted) on the phone after every tap.
import React, { useEffect, useMemo, useState } from 'react'
import { useStore, enqueue, saveDraft, loadDraft, rows } from '../../store/store.js'
import { useT } from '../../i18n.js'
import { uuid } from '../../store/crypto.js'
import { Btn, Card, Choices, Field, Note } from '../../ui/kit.jsx'
import { MEDICINES, QUOTA, PICKS, randInt, randomPositions, addDays, dateLabel, weekLabel, isAbx, weekStatus, pct } from '../../engine/calc.js'
import { baselineFor } from '../../select.js'

const countOf = (rs, ill) => rs.filter((r) => r.illness === ill).length

export function newDraft(week, cornerId) {
  return { id: uuid(), week, cornerId, phase: 'setup', mode: 'serial', first: '', last: '', start: null, dayRows: '', startDate: null, startRow: null,
    pos: 0, day: 0, rowInDay: 0, rows: [], steps: [], pickPos: { cough_cold: randomPositions(PICKS.cough_cold, QUOTA.cough_cold), diarrhoea: randomPositions(PICKS.diarrhoea, QUOTA.diarrhoea) },
    pending: null, refInput: '', topUp: null, syrup: '', syrupNA: false, checkerToday: true, createdAt: new Date().toISOString() }
}

export default function CountWizard({ draft: initial, onDone, onCancel }) {
  const s = useStore(); const t = useT()
  const [d, setD] = useState(initial)
  const update = (patch) => setD((old) => { const n = typeof patch === 'function' ? patch(old) : { ...old, ...patch }; saveDraft('count', n); return n })
  useEffect(() => { saveDraft('count', d) }, [])

  const total = d.mode === 'serial' && d.first !== '' && d.last !== '' ? Number(d.last) - Number(d.first) + 1 : null
  const curSerial = d.mode === 'serial' && d.start != null ? Number(d.first) + ((d.start - Number(d.first) + d.pos) % total) : null
  const curDate = d.mode === 'date_row' && d.startDate ? addDays(d.week, (d.startIdx + d.day) % 6) : null   // wraps from Thursday back to Saturday
  const curRow = d.mode === 'date_row' ? (d.day === 0 ? d.startRow + d.rowInDay : 1 + d.rowInDay) : null
  const nC = countOf(d.rows, 'cough_cold'), nD = countOf(d.rows, 'diarrhoea'), nP = countOf(d.rows, 'pneumonia')
  const quotasFull = nC >= QUOTA.cough_cold && nD >= QUOTA.diarrhoea
  const registerDone = d.mode === 'serial' && total != null && d.pos >= total
  const illLabel = (i) => t('ill.' + i)

  // ---------- step 1: where to start ----------
  if (d.phase === 'setup') {
    const validSerial = d.first !== '' && d.last !== '' && Number(d.last) >= Number(d.first)
    return (<Card title={`${t('thisWeek')}: ${weekLabel(d.week, t.lang)}`}>
      <p className="mut">{t('randomNote')}</p>
      <h3>{t('hasSerials')}</h3>
      <Choices value={d.mode} onChange={(v) => update({ mode: v, start: null, startDate: null })} options={[{ value: 'serial', label: t('yes') }, { value: 'date_row', label: t('no') }]} />
      {d.mode === 'serial' ? (<>
        <div className="grid2">
          <Field label={t('firstSerial')}><input inputMode="numeric" value={d.first} onChange={(e) => update({ first: e.target.value.replace(/\D/g, ''), start: null })} /></Field>
          <Field label={t('lastSerial')}><input inputMode="numeric" value={d.last} onChange={(e) => update({ last: e.target.value.replace(/\D/g, ''), start: null })} /></Field>
        </div>
        {d.start == null ? <Btn kind="pri" disabled={!validSerial} onClick={() => update({ start: randInt(Number(d.first), Number(d.last)) })}>{t('pickStart')}</Btn>
          : (<><p>{t('startAt')}</p><div className="big">{t.num(d.start)}</div>
            <p><Btn kind="pri" onClick={() => update({ phase: 'tap' })}>{t('startCount')}</Btn></p></>)}
      </>) : (<>
        {!d.startDate ? <Btn kind="pri" onClick={() => { const i = randInt(0, 5); update({ startIdx: i, startDate: addDays(d.week, i) }) }}>{t('pickStart')}</Btn> : (<>
          <Field label={t('rowsOnDay', { d: dateLabel(d.startDate, t.lang) })}><input inputMode="numeric" value={d.dayRows} onChange={(e) => update({ dayRows: e.target.value.replace(/\D/g, ''), startRow: null })} /></Field>
          {d.startRow == null ? <Btn kind="pri" disabled={!(Number(d.dayRows) > 0)} onClick={() => update({ startRow: randInt(1, Number(d.dayRows)) })}>{t('pickStart')}</Btn>
            : (<><div className="big">{t('startAtDate', { d: dateLabel(d.startDate, t.lang), r: d.startRow })}</div>
              <p><Btn kind="pri" onClick={() => update({ phase: 'tap' })}>{t('startCount')}</Btn></p></>)}
        </>)}
      </>)}
      <p><Btn onClick={onCancel}>{t('back')}</Btn></p>
    </Card>)
  }

  // ---------- step 2: one register row at a time ----------
  if (d.phase === 'tap') {
    const rowLabel = d.mode === 'serial' ? `${t('serialShort')} ${t.num(curSerial)}` : `${dateLabel(curDate, t.lang)} · ${t('row')} ${t.num(curRow)}`
    const advance = (o) => ({ ...o, pos: o.pos + 1, rowInDay: o.rowInDay + 1 })
    const chooseIll = (ill) => {
      if (ill === 'skip') return update((o) => ({ ...advance(o), steps: [...o.steps, { kind: 'skip' }] }))
      update({ pending: { illness: ill, medicine: null }, refInput: '' })
    }
    const chooseMed = (med) => {
      const ill = d.pending.illness
      const k = countOf(d.rows, ill) + 1
      const isPick = ill !== 'pneumonia' && d.pickPos[ill]?.includes(k)
      if (isPick) return update({ pending: { illness: ill, medicine: med, ask: true }, refInput: '' })
      update((o) => ({ ...advance(o), pending: null, steps: [...o.steps, { kind: 'child' }],
        rows: [...o.rows, { id: uuid(), seq: o.rows.length + 1, illness: ill, medicine: med, is_pick: false, expected: expectedRef(o) }] }))
    }
    const expectedRef = (o) => (o.mode === 'serial' ? String(Number(o.first) + ((o.start - Number(o.first) + o.pos) % total)) : `${curDate} #${curRow}`)
    const lock = () => {
      const typed = d.refInput.trim()
      const ref = d.mode === 'serial' ? typed : `${curDate} #${typed}`
      update((o) => ({ ...advance(o), pending: null, refInput: '', steps: [...o.steps, { kind: 'child', locked: true }],
        rows: [...o.rows, { id: uuid(), seq: o.rows.length + 1, illness: o.pending.illness, medicine: o.pending.medicine, is_pick: true, ref, expected: expectedRef(o) }] }))
    }
    const undo = () => update((o) => {
      const last = o.steps[o.steps.length - 1]
      if (!last || last.locked) return o
      return { ...o, pos: o.pos - 1, rowInDay: Math.max(0, o.rowInDay - 1), steps: o.steps.slice(0, -1), rows: last.kind === 'child' ? o.rows.slice(0, -1) : o.rows }
    })
    const lastStep = d.steps[d.steps.length - 1]
    const expectedNow = d.mode === 'serial' ? String(curSerial) : String(curRow)
    return (<Card title={rowLabel}>
      <div className="prog">
        <span>{illLabel('cough_cold')}: <b>{t.num(nC)}</b>/{t.num(QUOTA.cough_cold)}</span>
        <span>{illLabel('diarrhoea')}: <b>{t.num(nD)}</b>/{t.num(QUOTA.diarrhoea)}</span>
        <span>{illLabel('pneumonia')}: <b>{t.num(nP)}</b>/{t.num(QUOTA.pneumonia)}</span>
      </div>
      {quotasFull || registerDone ? (<>
        <Note kind="ok">{t('allDone')}</Note>
        <Btn kind="pri" onClick={() => update({ phase: 'finish' })}>{t('next')}</Btn>
      </>) : !d.pending ? (<>
        <h3>{t('whatWritten')}</h3>
        <p className="mut small">{t('excludeNote')}</p>
        <Choices value={null} onChange={chooseIll} options={[
          { value: 'cough_cold', label: illLabel('cough_cold'), disabled: nC >= QUOTA.cough_cold, note: nC >= QUOTA.cough_cold ? t('quotaFull', { n: QUOTA.cough_cold }) : null },
          { value: 'diarrhoea', label: illLabel('diarrhoea'), disabled: nD >= QUOTA.diarrhoea, note: nD >= QUOTA.diarrhoea ? t('quotaFull', { n: QUOTA.diarrhoea }) : null },
          { value: 'pneumonia', label: illLabel('pneumonia'), disabled: nP >= QUOTA.pneumonia, note: t('pneumoniaNote') },
          { value: 'skip', label: t('skipRow') }]} />
      </>) : !d.pending.ask ? (<>
        <h3>{illLabel(d.pending.illness)}: {t('whichMedicine')}</h3>
        <Choices value={null} onChange={chooseMed} options={MEDICINES.map((m) => ({ value: m, label: t('med.' + m) }))} />
        <Btn onClick={() => update({ pending: null })}>{t('back')}</Btn>
      </>) : (<>
        <h3>{d.mode === 'serial' ? t('typeSerial') : t('typeRow')}</h3>
        <Field label={`${illLabel(d.pending.illness)} · ${t('med.' + d.pending.medicine)}`}>
          <input inputMode="numeric" autoFocus value={d.refInput} onChange={(e) => update({ refInput: e.target.value.replace(/\D/g, '') })} />
        </Field>
        {d.refInput && d.refInput !== expectedNow && <Note kind="warn">{t('expected', { n: expectedNow })}</Note>}
        <Btn kind="pri" disabled={!d.refInput} onClick={lock}>{t('lockAnswer')}</Btn>
      </>)}
      <div className="row" style={{ marginTop: 14 }}>
        <Btn onClick={undo} disabled={!lastStep || lastStep.locked || !!d.pending}>{t('undo')}</Btn>
        {d.mode === 'date_row' && !d.pending && <Btn onClick={() => update((o) => ({ ...o, day: o.day + 1, rowInDay: 0 }))} disabled={d.day >= 6}>{t('nextDay')}</Btn>}
        {!d.pending && !quotasFull && <Btn onClick={() => update({ phase: 'finish' })}>{t('endCount')}</Btn>}
      </div>
    </Card>)
  }

  // ---------- step 3: top up the picks if the corner saw few children, then syrup and send ----------
  return <Finish d={d} update={update} t={t} s={s} onDone={onDone} />
}

function Finish({ d, update, t, s, onDone }) {
  const picks = d.rows.filter((r) => r.is_pick)
  const eligible = d.rows.filter((r) => r.illness !== 'pneumonia' && !r.is_pick)
  const need = Math.min(10, picks.length + eligible.length) - picks.length
  useEffect(() => {   // choose extra children at random if fewer than 10 picks were reached
    if (need > 0 && !d.topUp) {
      const order = randomPositions(need, eligible.length).map((i) => eligible[i - 1].id)
      update({ topUp: order, refInput: '' })
    }
  }, [need])
  if (need > 0 && !d.topUp) return <Card title={t('topUp')}><p>{t('loading')}</p></Card>   // never flash the summary before the extra picks
  const nextTop = d.topUp?.find((id) => !d.rows.find((r) => r.id === id)?.is_pick)
  if (nextTop) {
    const r = d.rows.find((x) => x.id === nextTop)
    const k = d.rows.filter((x) => x.illness === r.illness).indexOf(r) + 1
    return (<Card title={t('topUp')}>
      <Field label={t('topUpOne', { k, ill: t('ill.' + r.illness) }) + ` · ${t('med.' + r.medicine)}`}>
        <input inputMode="numeric" value={d.refInput} onChange={(e) => update({ refInput: e.target.value.replace(/\D/g, '') })} />
      </Field>
      {d.mode === 'serial' && d.refInput && d.refInput !== r.expected && <Note kind="warn">{t('expected', { n: r.expected })}</Note>}
      <Btn kind="pri" disabled={!d.refInput} onClick={() => update((o) => ({ ...o, refInput: '',
        rows: o.rows.map((x) => x.id === r.id ? { ...x, is_pick: true, ref: o.mode === 'serial' ? o.refInput : `${(x.expected || '').split(' #')[0]} #${o.refInput}` } : x) }))}>{t('lockAnswer')}</Btn>
    </Card>)
  }
  const prov = ['cough_cold', 'diarrhoea'].map((ill) => {
    const rs = d.rows.filter((r) => r.illness === ill), n = rs.length, x = rs.filter((r) => isAbx(r.medicine)).length
    const b = baselineFor(s, ill)
    const prev = rows(s, 'indicators').find((i) => i.corner_id === d.cornerId && i.illness === ill && i.week_start === addDays(d.week, -7))
    return { ill, n, x, ...weekStatus({ x, n, p: b?.p != null ? Number(b.p) : null, baselineLastWeek: b?.last_week, week: d.week, prev }) }
  })
  const save = async () => {
    await enqueue('aw_submit_count', {
      id: d.id, corner_id: d.cornerId, week_start: d.week, mode: d.mode,
      first_serial: d.mode === 'serial' ? Number(d.first) : null, last_serial: d.mode === 'serial' ? Number(d.last) : null,
      start_serial: d.mode === 'serial' ? d.start : null, start_date: d.mode === 'date_row' ? d.startDate : null, start_row: d.startRow,
      rows_looked: d.pos, syrup_bottles: d.syrupNA || d.syrup === '' ? null : Number(d.syrup), no_checker_today: !d.checkerToday,
      client_created_at: d.createdAt, device_id: navigator.userAgent.slice(0, 60),
      rows: d.rows.map(({ id, seq, illness, medicine, ref, is_pick }) => ({ id, seq, illness, medicine, ref: is_pick ? ref : null, is_pick }))
    }, { week: d.week, corner: d.cornerId, provisional: prov })
    await saveDraft('count', null)
    onDone()
  }
  return (<Card title={t('summary')}>
    <p className="mut">{t('provisional')}</p>
    <div className="grid2">{prov.map((p) => (<div className="kpi" key={p.ill}><span className="mut">{t('ill.' + p.ill)}</span>
      <b>{t.num(p.x)} / {t.num(p.n)} ({t.num(pct(p.prop))})</b><span className="small">{t('gaveAbx')}{p.limit != null && p.status !== 'baseline' ? ` · ${t('limit')} ${t.num(pct(p.limit))}` : ''}</span>
      <div><span className={`pill ${p.status}`}>{t('st.' + p.status)}</span></div></div>))}</div>
    <Field label={t('syrup')}><input inputMode="numeric" value={d.syrup} disabled={d.syrupNA} onChange={(e) => update({ syrup: e.target.value.replace(/\D/g, '') })} /></Field>
    <label className="row small"><input type="checkbox" checked={d.syrupNA} onChange={(e) => update({ syrupNA: e.target.checked })} /> {t('syrupNA')}</label>
    <h3>{t('checkerToday')}</h3>
    <Choices value={d.checkerToday ? 'y' : 'n'} onChange={(v) => update({ checkerToday: v === 'y' })} options={[{ value: 'y', label: t('yes') }, { value: 'n', label: t('checkerNo') }]} />
    <div className="row"><Btn onClick={() => update({ phase: 'tap' })}>{t('back')}</Btn>
      <Btn kind="pri" disabled={!d.syrupNA && d.syrup === ''} onClick={save}>{t('saveCount')}</Btn></div>
  </Card>)
}
