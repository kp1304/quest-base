// Everything the page knows right now, in one reactive object: when something in it changes, Vue redraws
// the parts of the page that use it. The other files in this folder read and change it.
import type { Entry } from '../ai'
import type { Items } from '../model'
import { reactive } from 'vue'

export interface Helper {
  host: string
  models: string[]
  seen: number
  version: number
  paired: number
  online: boolean
  hold?: string
}
/** A phone that may report about itself: an iPhone through a shortcut, an Android phone through Termux. */
export interface Phone {
  host: string
  seen: number
  termux: number
  asked: number
}
export interface Job {
  id: number
  host: string
  label: string
  status: string
}
export interface ModelGroup {
  label: string
  models: { value: string; name: string }[]
}

/** The newest helper. Computers with an older one get a note to update. */
export const HELPER_VERSION = 19

export const app = reactive({
  /** Where the items are kept: the homelab server, claude.ai, or this browser. */
  mode: '' as '' | 'server' | 'claude' | 'browser',
  ready: false,
  problem: '',
  signedOut: false,
  hasPasskeys: false,
  passkeys: -1, // -1: this browser cannot use them
  items: {} as Items,
  helpers: [] as Helper[],
  phones: [] as Phone[],
  sick: [] as { id: string; name: string; state: string }[],
  standby: null as null | { good: number; error: string },
  /** The address of your own AI chat, such as Open WebUI. Empty: no link in the menu. */
  chat: '',
  jobs: [] as Job[],
  review: null as { id: number; label: string; message: string; entries: Entry[] } | null,
  models: [] as ModelGroup[],
  model: '',
  noModel: 'No AI computer connected',
  busy: false,
  /** Goes up when the contacts were read from Nextcloud, so that page loads them again. */
  followed: 0,
})
