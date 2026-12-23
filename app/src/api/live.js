import { createClient } from '@supabase/supabase-js'
import { SUPABASE_URL, SUPABASE_ANON_KEY, API_FUNCTIONS } from '../config.js'
import { classify, ApiError } from './errors.js'

const sb = createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
  auth: { persistSession: true, autoRefreshToken: true, storageKey: 'aw-auth' }
})

export default {
  mode: 'live',
  async signIn(email, password) {
    let res
    try { res = await sb.auth.signInWithPassword({ email, password }) } catch (e) { throw classify(e) }
    if (res.error) {
      if (res.error.status === 0 || /fetch/i.test(res.error.message)) throw new ApiError(res.error.message, 'network')
      throw new ApiError(res.error.message, 'login')
    }
    return { userId: res.data.user.id, email: res.data.user.email }
  },
  async signUp(email, password) {
    const res = await sb.auth.signUp({ email, password })
    if (res.error) throw new ApiError(res.error.message, 'login')
    return { userId: res.data.user?.id, email, needsConfirm: !res.data.session }
  },
  async signOut() { try { await sb.auth.signOut() } catch { /* offline: local sign-out is enough */ } },
  async session() {
    const { data } = await sb.auth.getSession()
    return data.session ? { userId: data.session.user.id, email: data.session.user.email } : null
  },
  async rpc(fn, p) {
    if (!API_FUNCTIONS.includes(fn)) throw new ApiError('unknown function ' + fn, 'server', 'INVALID')
    let res
    try { res = await sb.rpc(fn, { p }) } catch (e) { throw classify(e) }
    if (res.error) {
      const e = res.error
      if (!e.code && /fetch|network|Load failed/i.test(e.message || '')) throw new ApiError(e.message, 'network')
      if (e.code === 'PGRST301' || e.code === 'PGRST303' || /JWT/i.test(e.message)) throw new ApiError(e.message, 'auth')
      throw classify(new Error(e.message))
    }
    return res.data
  }
}
