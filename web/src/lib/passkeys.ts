// Signing in with a passkey. The browser and the password manager do the work; the server checks the answer.
import { api } from './api'
import { base64url, readBase64url } from './base64'

const PK = () => (window as any).PublicKeyCredential
export const canPasskey = () => !!PK() && isSecureContext
export const passkeyError = (x: any) =>
  x.name === 'NotAllowedError'
    ? 'Cancelled, or it took too long. Try again.'
    : x.name === 'InvalidStateError'
      ? 'This device already has a passkey here.'
      : x.message + (/[.?!]$/.test(x.message) ? '' : '.')

export interface PasskeyList {
  passkeys: { id: string; name: string; created_at: number; used_at: number }[]
  site: string
  user: string
  here: string[]
}
/** Tells the password manager which passkeys still work, so it stops offering removed ones. */
const tidy = (j: PasskeyList) => {
  try {
    PK()
      ?.signalAllAcceptedCredentials?.({ rpId: j.site, userId: j.user, allAcceptedCredentialIds: j.here })
      ?.catch(() => {})
  } catch {}
  return j
}
export const listPasskeys = async () => tidy(await api({ op: 'passkeys' }))
export const removePasskey = async (id: string) => tidy(await api({ op: 'passkey_remove', id }))

/** Returns null when the server first wants an authenticator code. */
export const addPasskey = async (name: string, code: string): Promise<PasskeyList | null> => {
  const q = await api({ op: 'passkey_new', code })
  if (q.needCode) return null
  const c = (await navigator.credentials.create({
    publicKey: {
      challenge: readBase64url(q.challenge),
      rp: q.rp,
      user: { ...q.user, id: readBase64url(q.user.id) },
      pubKeyCredParams: [
        { type: 'public-key', alg: -7 },
        { type: 'public-key', alg: -257 },
      ],
      authenticatorSelection: { residentKey: 'required', requireResidentKey: true, userVerification: 'required' },
      excludeCredentials: q.have.map((id: string) => ({ type: 'public-key', id: readBase64url(id) })),
      attestation: 'none',
      timeout: 120000,
    },
  })) as any
  const r = c.response
  const key = r.getPublicKey?.()
  if (!key) throw new Error('This browser is too old for passkeys')
  return tidy(
    await api({
      op: 'passkey_add',
      id: c.id,
      name,
      client: base64url(r.clientDataJSON),
      auth: base64url(r.getAuthenticatorData()),
      key: base64url(key),
    }),
  )
}

/** The question is fetched early, because some browsers only show the prompt right after a press. */
export const passkeySignIn = () => {
  let ask: Promise<any>
  let at = 0
  const fresh = () => {
    at = Date.now()
    ask = api({ op: 'passkey_ask' })
    ask.catch(() => {})
    return ask
  }
  fresh()
  return async (stay: boolean) => {
    let q: any
    let c: any
    try {
      q = await (Date.now() - at > 240000 ? fresh() : ask)
      c = await navigator.credentials.get({
        publicKey: {
          challenge: readBase64url(q.challenge),
          rpId: q.site,
          userVerification: 'required',
          timeout: 120000,
        },
      })
      const r = c.response
      await api({
        op: 'passkey_login',
        id: c.id,
        client: base64url(r.clientDataJSON),
        auth: base64url(r.authenticatorData),
        signature: base64url(r.signature),
        stay,
      })
    } catch (x: any) {
      if (x.status === 404 && c)
        try {
          PK()
            .signalUnknownCredential?.({ rpId: q.site, credentialId: c.id })
            ?.catch(() => {})
        } catch {}
      fresh()
      throw x
    }
  }
}
export const deviceName = () => {
  const u = navigator.userAgent
  return /iPhone/.test(u)
    ? 'iPhone'
    : /iPad/.test(u) || (/Mac/.test(u) && navigator.maxTouchPoints > 1)
      ? 'iPad'
      : /Android/.test(u)
        ? 'Android phone'
        : /Windows/.test(u)
          ? 'Windows PC'
          : /Mac/.test(u)
            ? 'Mac'
            : /Linux/.test(u)
              ? 'Linux PC'
              : 'This device'
}
