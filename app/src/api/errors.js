// Three kinds of failure: no network (try later), server said no (show the reason), signed out (sign in again).
export class ApiError extends Error {
  constructor(message, kind, code) { super(message); this.kind = kind; this.code = code }
}
export function classify(err) {
  if (err instanceof ApiError) return err
  const msg = String(err?.message || err || '')
  if (/AW_AUTH|JWT|jwt|not signed in|Invalid Refresh Token|refresh_token/i.test(msg)) return new ApiError(msg, 'auth')
  const m = msg.match(/AW_([A-Z]+):?\s*(.*)/)
  if (m) return new ApiError(m[2] || msg, 'server', m[1])
  if (/fetch|network|Load failed|timeout|offline|ECONN|NetworkError/i.test(msg) || err?.name === 'TypeError') return new ApiError(msg, 'network')
  return new ApiError(msg, 'server', 'OTHER')
}
