// The conversation on the Chat page, one for each side. It is kept in this open page only: it survives going
// to another page, and is gone after a reload.
import { reactive } from 'vue'
import { api } from './api'
import { area } from './route'
import { app } from './store'

export interface Message {
  role: 'user' | 'assistant'
  content: string
}
interface Chat {
  messages: Message[]
  waiting: boolean
  /** The number of the question that is being answered. */
  job: number
  /** Goes up with every question and every stop, so an old answer is never taken for a new one. */
  turn: number
  error: string
}
const fresh = (): Chat => ({ messages: [], waiting: false, job: 0, turn: 0, error: '' })
const chats = reactive<Record<string, Chat>>({ personal: fresh(), work: fresh() })
export const chatHere = () => chats[area.value]

const wait = (ms: number) => new Promise(r => setTimeout(r, ms))

/** Sends the conversation, and looks every 1.5 seconds whether the answer is there. */
const ask = async (side: string) => {
  const c = chats[side]
  const turn = ++c.turn
  const wanted = () => c.turn === turn
  c.error = ''
  c.waiting = true
  try {
    const [host, ...model] = app.model.split('|')
    const { id } = await api({ op: 'chat', host, model: model.join('|'), messages: c.messages }, side)
    if (!wanted()) return void api({ op: 'cancel', id }, side).catch(() => {})
    c.job = id
    while (true) {
      await wait(1500)
      if (!wanted()) return
      if (app.signedOut) throw new Error('You were signed out. Ask it again.')
      // A moment without a connection is no reason to give up.
      const a = await api({ op: 'chat_answer', id }, side).catch(() => null)
      if (!wanted()) return
      if (!a || a.status === 'queued' || a.status === 'running') continue
      if (a.status !== 'done') throw new Error(a.error || 'That question is gone. Ask it again.')
      c.messages.push({ role: 'assistant', content: a.content.trim() || '(no answer)' })
      break
    }
  } catch (x: any) {
    if (wanted()) c.error = x.message || 'The AI could not answer.'
  }
  if (wanted()) {
    c.job = 0
    c.waiting = false
  }
}
export const sendChat = (text: string) => {
  chatHere().messages.push({ role: 'user', content: text })
  return ask(area.value)
}
export const askAgain = () => ask(area.value)
/** The answer is no longer wanted. */
export const stopChat = () => {
  const c = chatHere()
  if (c.job) api({ op: 'cancel', id: c.job }).catch(() => {})
  c.turn++
  c.job = 0
  c.waiting = false
}
export const newChat = () => {
  stopChat()
  chats[area.value] = fresh()
}
