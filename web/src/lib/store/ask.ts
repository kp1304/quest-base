// Telling the AI something. On the server the question waits in a list until one of your own computers
// answers it with Ollama. In the other two places the page asks the AI directly.
import { prompt, SCHEMA } from '../ai'
import { api } from '../api'
import { clean, hash, PUB } from '../model'
import { app } from './app'
import { here } from './items'
import { LOCAL, reviewDone, showLocal } from './review'
import { change } from './save'
import { fail } from './say'
import { sync } from './sync'

/** Claude itself, on a claude.ai page. */
let claude: any = null
export const useClaude = (c: any) => {
  claude = c
}

const askComputer = async (text: string) => {
  const [host, ...model] = app.model.split('|')
  if (!host) throw new Error('Connect a computer that runs Ollama first. You can still add things by hand.')
  await api({ op: 'ask', host, model: model.join('|'), label: text, prompt: prompt(text, here()), format: SCHEMA })
  app.jobs.push({ id: 0, host, label: text, status: 'queued' })
  sync().catch(() => {})
}
const askClaude = async (text: string) => {
  if (!claude) throw new Error('Claude is not available in this view. You can still add things by hand.')
  showLocal(await claude.json(prompt(text, here()), { cache: false }), text)
}
const askOllama = async (text: string) => {
  const r = await fetch('http://localhost:11434/api/chat', {
    method: 'POST',
    body: JSON.stringify({
      model: app.model,
      stream: false,
      think: false,
      format: SCHEMA,
      options: { temperature: 0, num_ctx: 16384 }, // 0: the same question gives the same answer
      messages: [{ role: 'user', content: prompt(text, here()) }],
    }),
  }).catch(() => {
    throw new Error('Could not reach Ollama at localhost:11434. Is it running?')
  })
  const j = await r.json()
  if (!r.ok) throw new Error(j.error || 'Ollama returned an error.')
  showLocal(JSON.parse(j.message.content), text)
}

/** Sends what somebody typed. Returns true when the text can be cleared. */
export const tellAi = async (text: string): Promise<boolean> => {
  if (/PRIVATE KEY/.test(text)) {
    fail('That was a private key. It was not saved or sent anywhere. Paste the .pub line instead.')
    return true
  }
  // A public key needs no AI: it is clear what it is.
  const pk = PUB.exec(text)
  if (pk) {
    change(
      [['k-' + hash(pk[1] + ' ' + pk[2]), clean('key', { name: pk[3] || pk[1], pub: text })]],
      'Saved that public key under SSH keys.',
    )
    return true
  }
  app.busy = true
  try {
    await (app.mode === 'server' ? askComputer : app.mode === 'claude' ? askClaude : askOllama)(text)
    return true
  } catch (x: any) {
    fail(
      x.code === 'rate_limited'
        ? 'Too many requests just now. Wait a minute, then try again.'
        : x.message || 'The AI could not answer. Your text is still in the box.',
    )
    return false
  } finally {
    app.busy = false
  }
}
export const cancelJob = (id: number) => {
  if (app.review?.id === id) reviewDone(id)
  if (id === LOCAL) app.jobs = []
  else api({ op: 'cancel', id }).then(sync).catch(fail)
}
