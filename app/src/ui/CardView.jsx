// The one-page A5 Bangla card for the IMCI corner. Built from the server's card, or provisionally from a count still on the phone.
import React from 'react'
import { tr } from '../i18n.js'
import { pct, weekLabel, dateLabel, bnDigits } from '../engine/calc.js'

export default function CardView({ payload, lang = 'bn', provisional }) {
  const t = (k, v) => tr(lang, k, v)
  const n = (v) => (lang === 'bn' ? bnDigits(v) : String(v))
  const ills = ['cough_cold', 'diarrhoea']
  return (<div className="a5" lang={lang}>
    <div className="small" style={{ color: '#5b6673' }}>{t('app')} · {payload.count_saturday ? dateLabel(payload.count_saturday, lang) : ''}</div>
    <h2>{t('cardTitle')}</h2>
    <div><b>{lang === 'bn' ? payload.corner_bn : payload.corner_en}</b> · {weekLabel(payload.week_start, lang)}</div>
    {(provisional || payload.not_double_checked) && <div className="note warn">{provisional ? t('provisional') : t('notDoubleChecked')}</div>}
    <div className="fig">{ills.map((ill) => {
      const j = payload[ill] || {}
      return (<div key={ill}><div><b>{t('ill.' + ill)}</b></div>
        <div style={{ fontSize: 22, fontWeight: 700 }}>{n(j.x ?? 0)} / {n(j.n ?? 0)} <span style={{ fontSize: 15 }}>({n(pct(j.prop))})</span></div>
        <div className="small">{t('cardFigure')}</div>
        <div className="small">{j.status && j.status !== 'baseline' && j.limit != null ? `${t('limit')} ${n(pct(j.limit))} · ` : ''}{t('st.' + (j.status || 'none'))}</div>
        {j.flag_open && <div className="small" style={{ color: '#b42323', fontWeight: 700 }}>{t('flag.open')}</div>}
        {Array.isArray(j.trend) && j.trend.length > 0 && (<><div className="small" style={{ marginTop: 6 }}>{t('last8')}</div>
          <div className="bars" aria-label={t('last8')}>{j.trend.map((w) => <i key={w.week} className={w.status} title={`${weekLabel(w.week, lang)}: ${pct(w.prop)}`} style={{ height: Math.max(3, Math.round((w.prop || 0) * 70)) + 'px' }} />)}</div></>)}
      </div>)
    })}</div>
    <div className="note ok" style={{ fontWeight: 600 }}>{t('imciRule')}</div>
    <h3 style={{ fontSize: 15, margin: '10px 0 4px' }}>{t('tellParents')}</h3>
    <p style={{ margin: 0 }}>{t('parentSentence')}</p>
    <h3 style={{ fontSize: 15, margin: '10px 0 4px' }}>{t('dangerSigns')}</h3>
    <ul style={{ margin: 0, paddingLeft: 18 }}>{[1, 2, 3, 4, 5, 6].map((k) => <li key={k}>{t('danger' + k)}</li>)}</ul>
    <p className="small" style={{ color: '#5b6673', marginTop: 10 }}>{t('cardNoRank')} {t('pendingApproval')}</p>
  </div>)
}

// A provisional card from a count that is still on the phone (the server makes the real one).
export function provisionalPayload({ corner, week, provisional, lang }) {
  const p = { corner_en: corner?.name_en, corner_bn: corner?.name_bn || corner?.name_en, week_start: week, count_saturday: null, not_double_checked: true }
  for (const x of provisional || []) p[x.ill] = { n: x.n, x: x.x, prop: x.prop, limit: x.limit, status: x.status, trend: [] }
  return p
}
