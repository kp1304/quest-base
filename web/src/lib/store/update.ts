// A page that stays open keeps running the old version after the server was updated. So it loads the new
// one by itself, or asks first when that could lose something.
import { toast } from 'vue-sonner'
import { api } from '../api'
import { panelOpen } from '../route'
import { ui } from '../ui'
import { saving } from './save'
import { pageIsOld } from './say'

let told = false
/** Every box somebody typed in. */
const typed = new Set<HTMLInputElement | HTMLTextAreaElement>()
addEventListener(
  'input',
  e => {
    const x = e.target
    if (
      x instanceof HTMLTextAreaElement ||
      (x instanceof HTMLInputElement && !/^(checkbox|radio|range|date)$/.test(x.type))
    )
      typed.add(x)
  },
  true,
)
/** The last line asks whoever listens, like the browser does when you close a tab: Files objects during an upload. */
const unsaved = () =>
  !!ui.dialog ||
  panelOpen() ||
  saving.waiting > 0 ||
  [...typed].some(x => x.isConnected && x.value) ||
  !dispatchEvent(new Event('beforeunload', { cancelable: true }))
api.onNewer = version => {
  pageIsOld()
  // By itself only once for each version, so it can never go round in circles. Without storage there is no
  // way to know, so then it always asks.
  let tried = true
  try {
    tried = sessionStorage.getItem('v') === String(version)
  } catch {}
  if (!tried && !unsaved()) {
    try {
      sessionStorage.setItem('v', String(version))
    } catch {}
    return location.reload()
  }
  if (told) return
  told = true
  toast('Quest base was updated', {
    id: 'newer',
    description: 'Reload to use the new version. Finish what you are typing first.',
    duration: Infinity,
    action: { label: 'Reload', onClick: () => location.reload() },
  })
}
