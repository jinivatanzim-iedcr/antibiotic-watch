// Component 2: Saturday messages and cards. The UH&FPO receives, reviews and sends; the corner provider receives and taps "received".
import React, { useState } from 'react'
import { useStore, rows, enqueue } from '../../store/store.js'
import { useT, tr } from '../../i18n.js'
import { Btn, Card, Note, Pill, Empty } from '../../ui/kit.jsx'
import CardView from '../../ui/CardView.jsx'
import { TaskList, VisitForm, VisitLog } from './Visits.jsx'
import { weekLabel, dateLabel } from '../../engine/calc.js'
import { byId, cornerName } from '../../select.js'

export default function C2() {
  const role = useStore((s) => s.cache.me?.role)
  return role === 'corner_provider' ? <ProviderInbox /> : <UhfpoC2 />
}

function UhfpoC2() {
  const t = useT()
  const [tab, setTab] = useState('inbox')
  const [task, setTask] = useState(null)
  if (task) return <VisitForm task={task} onDone={() => setTask(null)} />
  return (<>
    <nav className="tabs">{['inbox', 'tasks', 'visitLog', 'guidance'].map((k) => <button key={k} aria-pressed={tab === k} onClick={() => setTab(k)}>{t(k)}</button>)}</nav>
    {tab === 'inbox' && <Inbox />}
    {tab === 'tasks' && <TaskList onStart={setTask} />}
    {tab === 'visitLog' && <VisitLog />}
    {tab === 'guidance' && <Guidance />}
  </>)
}

async function shareText(text) {
  try { if (navigator.share) { await navigator.share({ text }); return } } catch { return }
  try { await navigator.clipboard.writeText(text) } catch { /* nothing more we can do */ }
}

function Inbox() {
  const s = useStore(); const t = useT()
  const me = s.cache.me
  const corners = byId(rows(s, 'corners'))
  const cards = byId(rows(s, 'cards').map((k) => ({ ...k, key: k.corner_id + k.week_start })), 'key')
  const receipts = rows(s, 'receipts')
  const sending = new Set(s.outbox.filter((m) => m.fn === 'aw_send_card').map((m) => m.p.card_id))
  const read = new Set([...receipts.filter((r) => r.user_id === me.user_id).map((r) => r.item_id), ...s.outbox.filter((m) => m.fn === 'aw_acknowledge').map((m) => m.p.item_id)])
  const msgs = rows(s, 'messages').filter((m) => m.audience === 'uhfpo').sort((a, b) => b.week_start.localeCompare(a.week_start))
  const [openCard, setOpenCard] = useState(null)
  if (!msgs.length) return <Card title={t('inbox')}><Empty>{t('nothingYet')}</Empty></Card>
  return (<>
    {openCard && <Card title={t('printCard')} right={<><Btn onClick={() => print()}>{t('print')}</Btn> <Btn onClick={() => setOpenCard(null)}>{t('back')}</Btn></>}><CardView payload={openCard.payload} lang="bn" /></Card>}
    <Card title={t('inbox')}>
      <ul className="list">{msgs.slice(0, 40).map((m) => {
        const k = cards[m.corner_id + m.week_start]
        const got = k && receipts.find((r) => r.item_type === 'card' && r.item_id === k.id && r.user_id !== me.user_id)
        const text = t.lang === 'bn' ? m.text_bn : m.text_en
        return (<li key={m.id}>
          <div className="row"><b>{cornerName(corners[m.corner_id], t.lang)}</b><span className="mut">{weekLabel(m.week_start, t.lang)}</span>
            {m.not_double_checked && <Pill s="above">{t('notDoubleChecked')}</Pill>}{!read.has(m.id) && <Pill s="info">{t('newMsg')}</Pill>}</div>
          <p style={{ margin: '6px 0' }}>{text}</p>
          <div className="row">
            {k && <Btn onClick={() => setOpenCard(k)}>{t('printCard')}</Btn>}
            {k && k.status === 'draft' && !sending.has(k.id) && <Btn kind="pri" onClick={() => enqueue('aw_send_card', { card_id: k.id })}>{t('sendCard')}</Btn>}
            {k && (k.status === 'sent' || sending.has(k.id)) && <Pill s="within">{sending.has(k.id) ? t('savedPending') : t('cardSent')}</Pill>}
            {k && k.status === 'sent' && <span className="small">{got ? `${t('receivedBy')} · ${dateLabel(got.received_at, t.lang)}` : t('notReceived')}</span>}
            <Btn onClick={() => shareText(text)}>{t('share')}</Btn>
            {!read.has(m.id) && <Btn onClick={() => enqueue('aw_acknowledge', { item_type: 'message', item_id: m.id })}>{t('received')}</Btn>}
          </div></li>)
      })}</ul>
    </Card>
  </>)
}

function ProviderInbox() {
  const s = useStore(); const t = useT()
  const me = s.cache.me
  const cards = rows(s, 'cards').filter((k) => k.status === 'sent').sort((a, b) => b.week_start.localeCompare(a.week_start))
  const msgs = byId(rows(s, 'messages').filter((m) => m.audience === 'corner').map((m) => ({ ...m, w: m.week_start })), 'w')
  const myReceipts = byId(rows(s, 'receipts').filter((r) => r.user_id === me.user_id), 'item_id')
  const acking = new Set(s.outbox.filter((m) => m.fn === 'aw_acknowledge').map((m) => m.p.item_id))
  const [sel, setSel] = useState(null)
  const card = sel ? cards.find((k) => k.id === sel) : cards[0]
  if (!card) return (<><Card title={t('yourCards')}><Empty>{t('nothingYet')}</Empty></Card><Guidance /></>)
  const rec = myReceipts[card.id], msg = msgs[card.week_start]
  return (<>
    <Card title={`${t('yourCards')} · ${weekLabel(card.week_start, t.lang)}`} right={<Btn onClick={() => print()}>{t('print')}</Btn>}>
      {msg && <Note>{t.lang === 'bn' ? msg.text_bn : msg.text_en}</Note>}
      <div className="row" style={{ margin: '8px 0' }}>
        {rec && <span className="small">{t('receivedOn', { d: dateLabel(rec.received_at, t.lang) })}</span>}
        {rec && rec.item_version < card.version && <Pill s="above">{t('updatedSince')}</Pill>}
        {(!rec || rec.item_version < card.version) && !acking.has(card.id) && <Btn kind="pri" onClick={async () => {
          await enqueue('aw_acknowledge', { item_type: 'card', item_id: card.id })
          if (msg) await enqueue('aw_acknowledge', { item_type: 'message', item_id: msg.id })
        }}>{t('received')}</Btn>}
        {acking.has(card.id) && <Pill s="above">{t('savedPending')}</Pill>}
      </div>
      <CardView payload={card.payload} lang={t.lang} />
    </Card>
    <Card title={t('history')}>
      <div className="row">{cards.map((k) => <Btn key={k.id} onClick={() => setSel(k.id)} kind={k.id === card.id ? 'pri' : ''}>{weekLabel(k.week_start, t.lang)}{!myReceipts[k.id] ? ' •' : ''}</Btn>)}</div>
    </Card>
    <Guidance />
  </>)
}

export function Guidance() {
  const t = useT()
  return (<Card title={t('guidance')}>
    <Note kind="ok"><b>{t('imciRule')}</b></Note>
    <h3>{t('tellParents')}</h3><p>{t('parentSentence')}</p>
    <h3>{t('dangerSigns')}</h3><ul>{[1, 2, 3, 4, 5, 6].map((k) => <li key={k}>{t('danger' + k)}</li>)}</ul>
    <p className="small mut">{t('pendingApproval')}</p>
  </Card>)
}
