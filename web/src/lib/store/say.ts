// Telling somebody something: the small messages at the edge of the page.
import { toast } from 'vue-sonner'

export const say = (message: string, list: string[] = [], undo?: () => void) =>
  toast(message, {
    description: list.join('\n') || undefined,
    duration: list.length || message.length > 90 ? 20000 : 6000,
    action: undo ? { label: 'Undo', onClick: undo } : undefined,
  })
/** Like say, for things that are not items and know how to undo themselves. */
export const sayUndo = (message: string, back?: () => void) =>
  toast(message, { duration: 10000, action: back ? { label: 'Undo', onClick: back } : undefined })

let old = false
/** Called when the server runs a newer version than this page. */
export const pageIsOld = () => {
  old = true
}
export const fail = (x: any) => {
  // An old page may not understand what a newer server answers. Reloading solves that, so don't bother anybody.
  if (old && x instanceof TypeError) return void console.warn(x)
  toast.error(x?.message || String(x))
}

/** Copies a text, and says so. Only works on https or localhost. */
export const copy = (text: string, message: string) =>
  navigator.clipboard.writeText(text).then(
    () => say(message),
    () => fail('This browser does not allow copying here.'),
  )
