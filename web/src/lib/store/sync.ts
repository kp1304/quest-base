// Asks the server how things are: connected computers and phones, AI jobs, what does not work.
import type { Job } from './app'
import { api } from '../api'
import { followNextcloud } from '../contacts'
import { canPasskey } from '../passkeys'
import { closeDialog, ui } from '../ui'
import { app } from './app'
import { setModels } from './models'
import { openReview, opened } from './review'
import { fail, say } from './say'

/** The daily look at Nextcloud. When it does not work, the Contacts page says so. */
const followContacts = async (sides: string[]) => {
  for (const s of sides)
    await followNextcloud(s, true).then(
      did => {
        if (did) app.followed++
      },
      () => {
        app.followed++
      },
    )
}

/** When somebody is connecting a computer: the time they started, so the page can say when it is there. */
let joining = 0
export const waitForComputer = (since: number) => {
  joining = since
}
export const isJoining = () => joining > 0

let asking = false
export const sync = async () => {
  if (asking) return
  asking = true
  try {
    const j = await api({ op: 'status' })
    if (JSON.stringify(app.helpers) !== JSON.stringify(j.helpers)) app.helpers = j.helpers
    app.phones = j.phones || []
    app.sick = j.sick || []
    app.standby = j.standby || null
    app.chat = j.chat || ''
    app.passkeys = canPasskey() ? j.passkeys : -1
    setModels(
      app.helpers
        .filter(h => h.models.length)
        .map(h => ({
          label: h.host + (h.online ? '' : ' (offline)'),
          models: h.models.map(m => ({ value: h.host + '|' + m, name: m })),
        })),
      'No AI computer connected',
    )
    if (j.contacts_due?.length) followContacts(j.contacts_due)
    if (joining) {
      const h = app.helpers.find(x => x.online && x.paired >= joining)
      if (h) {
        joining = 0
        if (ui.dialog === 'computer') closeDialog()
        say(`${h.host} is connected. Its first scan is on the way.`)
      }
    }
    // Claiming a job takes it off the list, and only one page can do that. So a failure is told once.
    for (const x of j.jobs.filter((y: Job) => y.status === 'error')) {
      const a = await api({ op: 'claim', id: x.id })
      if (a.gone) continue
      fail(`${x.host} could not do “${x.label}”: ${a.error}`)
    }
    app.jobs = j.jobs.filter((x: Job) => x.status !== 'error')
    for (const x of app.jobs.filter(y => y.status === 'done' && !opened.has(y.id))) {
      opened.add(x.id)
      await openReview(x, false)
    }
  } finally {
    asking = false
  }
}
