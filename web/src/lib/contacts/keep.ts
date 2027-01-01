// Where contacts are kept: on the server.
import type { Contacts } from './contact'
import { api } from '../api'
import { blank, cleanContact } from './contact'

export const loadContacts = async (): Promise<Contacts> =>
  Object.fromEntries(
    Object.entries(await api({ op: 'contacts' })).map(([i, c]) => [
      i,
      cleanContact(c) || { ...blank(), name: 'Unnamed' },
    ]),
  )
/** Saves and removes together. Long lists go in several parts, saving first. */
export const sendContacts = async (save: Contacts, drop: string[], progress: (n: number) => void = () => {}) => {
  let part: Contacts = {}
  let size = 0
  let n = 0
  const send = async (d: string[] = []) => {
    await api({ op: 'contacts_change', save: part, drop: d })
    part = {}
    size = 0
    progress(n)
  }
  for (const [i, c] of Object.entries(save)) {
    const l = new TextEncoder().encode(JSON.stringify(c)).length + 80
    if (size + l > 200000) await send()
    part[i] = c
    size += l
    n++
  }
  await send(drop)
}
