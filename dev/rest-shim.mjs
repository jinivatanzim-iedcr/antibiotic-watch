// LOCAL TESTING ONLY: a minimal stand-in for Supabase's GoTrue (/auth/v1) and PostgREST (/rest/v1/rpc) in front of
// a local PostgreSQL, so the live build of the app can be tested end to end without internet. Not for production.
import http from 'node:http'
import crypto from 'node:crypto'
import pg from 'pg'
const pool = new pg.Pool({ host: '/tmp', port: 5544, user: 'postgres', database: process.env.PGDATABASE || 'aw' })
const SECRET = 'local-test-secret'
const b64u = (b) => Buffer.from(b).toString('base64url')
function jwt(payload) {
  const h = b64u(JSON.stringify({ alg: 'HS256', typ: 'JWT' })), p = b64u(JSON.stringify(payload))
  return `${h}.${p}.${b64u(crypto.createHmac('sha256', SECRET).update(h + '.' + p).digest())}`
}
function verify(tok) {
  const [h, p, s] = String(tok || '').split('.')
  if (!s || b64u(crypto.createHmac('sha256', SECRET).update(h + '.' + p).digest()) !== s) return null
  const c = JSON.parse(Buffer.from(p, 'base64url'))
  return c.exp * 1000 > Date.now() ? c : null
}
const refresh = new Map()
function session(u) {
  const exp = Math.floor(Date.now() / 1000) + 3600, rt = crypto.randomUUID()
  refresh.set(rt, u)
  const user = { id: u.id, email: u.email, aud: 'authenticated', role: 'authenticated', app_metadata: {}, user_metadata: {}, created_at: new Date().toISOString() }
  return { access_token: jwt({ sub: u.id, email: u.email, role: 'authenticated', aud: 'authenticated', exp }), token_type: 'bearer', expires_in: 3600, expires_at: exp, refresh_token: rt, user }
}
const send = (res, code, body) => { res.writeHead(code, { 'content-type': 'application/json', 'access-control-allow-origin': '*', 'access-control-allow-headers': '*', 'access-control-allow-methods': '*' }); res.end(body === undefined ? '' : JSON.stringify(body)) }
http.createServer(async (req, res) => {
  if (req.method === 'OPTIONS') return send(res, 204)
  let body = ''; for await (const c of req) body += c
  const url = new URL(req.url, 'http://x'); let j = {}; try { j = body ? JSON.parse(body) : {} } catch { /* empty */ }
  try {
    if (url.pathname === '/auth/v1/token' && url.searchParams.get('grant_type') === 'password') {
      const r = await pool.query('select id, email from auth.users where email = lower($1) and encrypted_password = auth.demo_hash($1, $2)', [j.email, j.password])
      if (!r.rows.length) return send(res, 400, { error: 'invalid_grant', error_description: 'Invalid login credentials', msg: 'Invalid login credentials', code: 400 })
      return send(res, 200, session(r.rows[0]))
    }
    if (url.pathname === '/auth/v1/token' && url.searchParams.get('grant_type') === 'refresh_token') {
      const u = refresh.get(j.refresh_token); if (!u) return send(res, 400, { error: 'invalid_grant', msg: 'Invalid Refresh Token' })
      return send(res, 200, session(u))
    }
    if (url.pathname === '/auth/v1/signup') {
      const r = await pool.query("insert into auth.users(email, encrypted_password) values (lower($1), auth.demo_hash($1, $2)) returning id, email", [j.email, j.password])
      return send(res, 200, session(r.rows[0]))
    }
    if (url.pathname === '/auth/v1/logout') return send(res, 204)
    if (url.pathname === '/auth/v1/user') {
      const c = verify((req.headers.authorization || '').replace('Bearer ', '')); if (!c) return send(res, 401, { msg: 'invalid JWT' })
      return send(res, 200, { id: c.sub, email: c.email, aud: 'authenticated', role: 'authenticated' })
    }
    const m = url.pathname.match(/^\/rest\/v1\/rpc\/(aw_[a-z_0-9]+)$/)
    if (m) {
      const c = verify((req.headers.authorization || '').replace('Bearer ', ''))
      if (!c) return send(res, 401, { code: 'PGRST301', message: 'JWT expired' })
      const client = await pool.connect()
      try {
        await client.query('begin')
        await client.query("select set_config('request.jwt.claims', $1, true)", [JSON.stringify({ sub: c.sub, role: 'authenticated' })])
        await client.query('set local role authenticated')
        const r = await client.query(`select public.${m[1]}($1::jsonb) as r`, [JSON.stringify(j.p ?? {})])
        await client.query('commit')
        return send(res, 200, r.rows[0].r)
      } catch (e) { await client.query('rollback'); return send(res, 400, { code: e.code || 'P0001', message: e.message }) } finally { client.release() }
    }
    send(res, 404, { message: 'not found ' + url.pathname })
  } catch (e) { send(res, 500, { message: e.message }) }
}).listen(54321, () => console.log('shim on http://localhost:54321'))
