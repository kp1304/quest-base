// Talks to the homelab server. Everything it may do is listed in api.php.
import { area, SERVER } from './route'

export const VERSION: number = +__APP_VERSION__

export class ApiError extends Error {
  constructor(
    message: string,
    public status = 0,
    public login = false,
    public passkeys = false,
    public reachable = false,
  ) {
    super(message)
  }
}
export const api = async (body?: any, side = area.value): Promise<any> => {
  const r = await fetch(
    SERVER + '/api.php',
    body
      ? {
          method: 'POST',
          headers: { 'Content-Type': 'application/json', 'X-Quest': '1' },
          body: JSON.stringify({ ...body, side }),
        }
      : { headers: { 'X-Quest': '1' }, cache: 'no-store' },
  )
  const now = Number(r.headers.get('x-quest-version')) || 0
  if (now > VERSION && VERSION) api.onNewer(now)
  const json = (r.headers.get('content-type') || '').includes('json')
  const j = json ? await r.json().catch(() => ({})) : {}
  if (r.status === 401 && j.login) {
    api.onSignedOut(!!j.passkeys)
    throw new ApiError('Please sign in', 401, true)
  }
  if (!r.ok || !json)
    throw new ApiError(
      j.error || 'The server answered ' + r.status,
      r.status,
      false,
      false,
      json || r.status === 403 || r.status >= 500,
    )
  return j
}
api.onSignedOut = (_passkeys: boolean) => {}
/** The server was updated while this page was open. */
api.onNewer = (_version: number) => {}
