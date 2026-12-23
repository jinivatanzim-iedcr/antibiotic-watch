import React from 'react'
export const Card = ({ title, children, right }) => (
  <section className="card">{title && <div className="row"><h2 style={{ flex: 1 }}>{title}</h2>{right}</div>}{children}</section>)
export const Btn = ({ kind, block, ...p }) => <button type="button" className={`btn ${kind || ''} ${block ? 'block' : ''}`} {...p} />
export function Choices({ options, value, onChange, disabled }) {
  return (<div className="choices" role="group">{options.map((o) => (
    <button type="button" key={o.value} className="choice" aria-pressed={value === o.value} disabled={disabled || o.disabled}
      onClick={() => onChange(o.value)}>{o.label}{o.note && <div className="small" style={{ opacity: 0.8 }}>{o.note}</div>}</button>))}</div>)
}
export function ConfirmBtn({ onConfirm, children, again, ...p }) {
  const [armed, setArmed] = React.useState(false)
  React.useEffect(() => { if (!armed) return; const t = setTimeout(() => setArmed(false), 4000); return () => clearTimeout(t) }, [armed])
  return <Btn kind={armed ? 'warn' : p.kind} {...p} onClick={() => (armed ? (setArmed(false), onConfirm()) : setArmed(true))}>{armed ? again : children}</Btn>
}
export const Field = ({ label, children }) => <label className="field"><span>{label}</span>{children}</label>
export const Pill = ({ s, children }) => <span className={`pill ${s}`}>{children}</span>
export const Note = ({ kind, children }) => <div className={`note ${kind || ''}`}>{children}</div>
export const Empty = ({ children }) => <p className="mut">{children}</p>
