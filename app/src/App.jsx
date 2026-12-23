import React, { useEffect, useState } from 'react'
import { useStore, signOut, setLang, syncNow, setDemoOffline, resetDemo, dropFailed } from './store/store.js'
import { useT } from './i18n.js'
import { placeOf } from './select.js'
import Login from './screens/Login.jsx'
import C1 from './screens/c1/C1.jsx'
import C2 from './screens/c2/C2.jsx'
import C3 from './screens/c3/C3.jsx'
import Visits from './screens/c2/Visits.jsx'
import Admin from './screens/admin/Admin.jsx'
import { Btn, Note, ConfirmBtn } from './ui/kit.jsx'

// Which parts of the app each role can open. The database enforces the same rules on its side.
export const ACCESS = {
  counter: ['c1'], checker: ['c1'], uhfpo: ['c1', 'c2', 'c3'], supervisor: ['visits'],
  civil_surgeon: ['c3'], corner_provider: ['c2'], admin: ['admin']
}

export function useRoute() {
  const [h, setH] = useState(location.hash)
  useEffect(() => { const f = () => setH(location.hash); addEventListener('hashchange', f); return () => removeEventListener('hashchange', f) }, [])
  return h.replace(/^#\/?/, '').split('/').filter(Boolean)
}
export const go = (path) => { location.hash = '#/' + path }

function SignOutBtn() {
  const s = useStore(); const t = useT()
  const [ask, setAsk] = useState(false)
  if (!s.outbox.length) return <button onClick={() => signOut()}>{t('signOut')}</button>
  return ask ? (<span className="row small" style={{ background: '#fff', color: 'var(--ink)', borderRadius: 8, padding: '4px 8px' }}>
    {t('wipeWarn', { n: s.outbox.length }).split('.')[0]}. <button style={{ color: 'var(--ink)', borderColor: 'var(--line)' }} onClick={() => signOut()}>{t('signOut')}</button>
    <button style={{ color: 'var(--ink)', borderColor: 'var(--line)' }} onClick={() => setAsk(false)}>{t('cancel')}</button></span>)
    : <button onClick={() => setAsk(true)}>{t('signOut')}</button>
}

function SyncBar() {
  const s = useStore()
  const t = useT()
  const n = s.outbox.length
  const time = s.sync.lastSync ? new Date(s.sync.lastSync).toLocaleTimeString(t.lang === 'bn' ? 'bn-BD' : 'en-GB', { hour: '2-digit', minute: '2-digit' }) : null
  return (<div className="syncbar" role="status" aria-live="polite">
    <span className={`dot ${s.sync.online ? '' : 'off'}`} aria-hidden /> <b>{s.sync.syncing ? t('syncing') : s.sync.online ? t('online') : t('offline')}</b>
    <span>{n ? t('waiting', { n }) : t('allSent')}</span>
    {time && <span className="mut">{t('lastSync', { t: time })}</span>}
    <span style={{ flex: 1 }} />
    <Btn onClick={() => syncNow()} disabled={s.sync.syncing}>{t('syncNow')}</Btn>
  </div>)
}

function Problems() {
  const s = useStore(); const t = useT()
  if (!s.failed.length && !s.sync.needsLogin) return null
  return (<div style={{ padding: '0 14px' }}>
    {s.sync.needsLogin && <Note kind="warn">{t('needsLogin')} <Btn onClick={() => signOut()}>{t('signIn')}</Btn></Note>}
    {s.failed.map((f) => (<Note key={f.id} kind="bad">
      <b>{f.kind === 'conflict' ? t('conflict') : t('refused')}:</b> {f.kind === 'conflict' ? t('conf.' + f.error) : f.error} <span className="mut small">({f.fn})</span>{' '}
      <Btn onClick={() => dropFailed(f.id)}>{t('dismiss')}</Btn></Note>))}
  </div>)
}

function Home({ comps }) {
  const t = useT(); const s = useStore()
  const role = s.cache.me?.role
  return (<div className="tiles">{comps.map((c) => (
    <button key={c} className="tile" onClick={() => go(c)}><b>{t('comp.' + c)}</b>
      <span className="mut">{t(c === 'c1' && role === 'checker' ? 'comp.c1.dk' : c === 'c2' && role === 'corner_provider' ? 'comp.c2.dp' : 'comp.' + c + '.d')}</span></button>))}</div>)
}

export default function App() {
  const s = useStore()
  const t = useT()
  const route = useRoute()
  useEffect(() => { document.documentElement.lang = s.lang }, [s.lang])
  if (s.status === 'boot') return <main><p>{t('loading')}</p></main>
  const demo = s.mode === 'demo'
  const banner = demo && (<div className="demo"><b>{t('demoBanner')}</b>
    {s.status === 'ready' && <label><input type="checkbox" checked={s.demoOffline} onChange={(e) => setDemoOffline(e.target.checked)} /> {t('demoOffline')}</label>}
    <ConfirmBtn onConfirm={() => resetDemo()} again={t('tapAgain')}>{t('demoReset')}</ConfirmBtn></div>)
  if (s.status !== 'ready') return (<>{banner}<Login /></>)
  const me = s.cache.me
  const comps = me ? ACCESS[me.role] || [] : []
  const comp = route[0]
  const allowed = comps.includes(comp)
  let body
  if (!me) body = s.sync.syncing || !s.cache.lastPull ? <p>{t('loading')}</p> : <Note kind="warn">{t('noRole')}</Note>
  else if (!comp || !allowed) body = <Home comps={comps} />
  else if (comp === 'c1') body = <C1 route={route.slice(1)} />
  else if (comp === 'c2') body = <C2 route={route.slice(1)} />
  else if (comp === 'c3') body = <C3 />
  else if (comp === 'visits') body = <Visits route={route.slice(1)} />
  else if (comp === 'admin') body = <Admin />
  return (<>
    <header className="top">
      <h1><a href="#/" style={{ color: '#fff', textDecoration: 'none' }}>{t('app')}</a></h1>
      <span className="who">{me ? `${t('role.' + me.role)} · ${placeOf(s)}` : s.session.email}</span>
      <span className="sp" />
      <button onClick={() => setLang(s.lang === 'bn' ? 'en' : 'bn')} aria-label="language">{t('language')}</button>
      <SignOutBtn />
    </header>
    {banner}
    <SyncBar />
    {s.session.offline && <div style={{ padding: '8px 14px 0' }}><Note>{t('signedOffline')}</Note></div>}
    {s.stashed && <div style={{ padding: '8px 14px 0' }}><Note kind="warn">{t('stashed')}</Note></div>}
    <Problems />
    <main>
      {comp && allowed && comps.length > 1 && (<nav className="tabs" aria-label="components">{comps.map((c) =>
        <button key={c} aria-pressed={c === comp} onClick={() => go(c)}>{t('comp.' + c)}</button>)}</nav>)}
      {body}
    </main>
  </>)
}
