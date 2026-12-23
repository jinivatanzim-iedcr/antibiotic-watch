// The build decides the mode: with Supabase settings it is the live app; without them, the demo.
let api = null
export async function getApi() {
  if (api) return api
  if (import.meta.env.MODE !== 'demo' && import.meta.env.VITE_SUPABASE_URL && import.meta.env.VITE_SUPABASE_ANON_KEY) {
    api = (await import('./live.js')).default
  } else {
    api = (await import('./demo.js')).default
  }
  return api
}
