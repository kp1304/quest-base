// Sending files and folders to Nextcloud, one after the other.
import type { Ref } from 'vue'
import { onMounted, onUnmounted, reactive } from 'vue'
import { api } from '@/lib/api'
import type { Entry } from '@/lib/files'
import { join, upload } from '@/lib/files'
import { fail, say } from '@/lib/store'
import { confirm } from '@/lib/ui'

export interface Upload {
  name: string
  size: number
  sent: number
  error: string
  stop: AbortController
}
/** `dir` and `entries` are the folder you look at. `reload` shows a folder again when everything has arrived. */
export const useUploads = (
  dir: Ref<string>,
  entries: Ref<Entry[] | undefined>,
  reload: (path: string) => Promise<void>,
) => {
  const jobs = reactive<Upload[]>([])
  /** Each upload waits for the one before it. */
  let chain = Promise.resolve()
  /** Files into this folder. Asks first when one is already there. */
  const add = async (files: File[]) => {
    if (!files.length) return
    const to = dir.value
    const there = new Set(entries.value?.map(e => e.name))
    const twice = files.filter(f => there.has(f.name))
    if (
      twice.length &&
      !(await confirm({
        title: twice.length === 1 ? `Replace ${twice[0].name}?` : `Replace ${twice.length} files?`,
        text: 'Files with the same name are already here. Nextcloud keeps the old versions for a while.',
        yes: 'Replace',
        danger: true,
      }))
    )
      files = files.filter(f => !there.has(f.name))
    queue(
      files.map(f => ({ f, path: join(to, f.name), over: there.has(f.name) })),
      to,
    )
  }
  const queue = (list: { f: File; path: string; over: boolean }[], to: string) => {
    for (const { f, path, over: replace } of list) {
      const j = reactive<Upload>({ name: f.name, size: f.size, sent: 0, error: '', stop: new AbortController() })
      jobs.push(j)
      chain = chain.then(async () => {
        try {
          if (!j.stop.signal.aborted) await upload(f, path, replace, j.stop.signal, n => (j.sent = n))
          drop(j)
          if (dir.value === to && !jobs.some(x => !x.error)) await reload(to)
        } catch (x: any) {
          if (j.stop.signal.aborted) drop(j)
          else j.error = x.message
        }
      })
    }
  }
  /** A whole folder: makes the folders first, then sends what is in them. Nothing that is already there is replaced. */
  const addFolder = async (files: File[]) => {
    const to = dir.value
    const list = files.filter(f => !f.webkitRelativePath.split('/').some(p => p === '.DS_Store' || p === 'Thumbs.db'))
    if (!list.length) return
    const dirs = [
      ...new Set(
        list.flatMap(f => {
          const p = f.webkitRelativePath.split('/').slice(0, -1)
          return p.map((_, i) => p.slice(0, i + 1).join('/'))
        }),
      ),
    ].sort()
    say(`Making ${dirs.length} ${dirs.length === 1 ? 'folder' : 'folders'} for ${list.length} files.`)
    for (const d of dirs) {
      try {
        await api({ op: 'nc_mkdir', path: join(to, d) })
      } catch (x: any) {
        if (!/already there/.test(x.message)) return fail(x)
      }
    }
    queue(
      list.map(f => ({ f, path: join(to, f.webkitRelativePath), over: false })),
      to,
    )
  }
  const drop = (j: Upload) => {
    const i = jobs.indexOf(j)
    if (i >= 0) jobs.splice(i, 1)
  }
  const cancel = (j: Upload) => {
    j.stop.abort()
    drop(j)
  }
  /** Closing the page now would stop the uploads, so the browser asks first. */
  const leave = (e: BeforeUnloadEvent) => {
    if (jobs.some(j => !j.error)) e.preventDefault()
  }
  onMounted(() => addEventListener('beforeunload', leave))
  onUnmounted(() => removeEventListener('beforeunload', leave))

  return { jobs, add, addFolder, cancel }
}
