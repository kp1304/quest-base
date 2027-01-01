// The sites the news comes from: adding, removing, and which ones fit what you like.
import type { Ref } from 'vue'
import { computed, ref } from 'vue'
import { api } from '@/lib/api'
import type { NewsState } from '@/lib/news'
import { IDEAS } from '@/lib/news'
import { fail, say } from '@/lib/store'
import { confirm } from '@/lib/ui'

/** `failed` is called when a site could not be added, so the page can open the list that says why. */
export const useSites = (state: Ref<NewsState | undefined>, failed: () => void) => {
  const url = ref('')
  const error = ref('')
  /** The address that is being added, or how far "Add these" is. */
  const busy = ref('')
  const ideas = computed(() =>
    IDEAS.filter(i => !state.value?.feeds.some(f => f.name === i.name || f.url.replace(/^http:/, 'https:') === i.url)),
  )
  // What fits comes from your own words, so it also works without an AI.
  const fitting = computed(() => ideas.value.filter(i => i.fits.test(state.value?.likes || '')))
  const others = computed(() => ideas.value.filter(i => !fitting.value.includes(i)))
  const offers = computed(() => fitting.value.length + (state.value?.sites.length || 0))
  /** Adds everything that fits, one after the other. */
  const addAll = async () => {
    const missed: string[] = []
    const all = [...fitting.value]
    for (const [n, i] of all.entries()) {
      busy.value = `Adding ${n + 1} of ${all.length}…`
      try {
        state.value = await api({ op: 'feed_add', url: i.url, name: i.name })
      } catch (x: any) {
        missed.push(`${i.name}: ${x.message}`)
      }
    }
    busy.value = ''
    error.value = missed.join('. ')
    if (missed.length < all.length) say(`Added ${all.length - missed.length} sites.`)
  }
  const noSite = (id: number) =>
    api({ op: 'site_no', id }).then(s => {
      state.value = s
    }, fail)
  /** Any address of a site will do: the server finds the feed. */
  const add = async (u: string, name = '') => {
    if (!u.trim() || busy.value) return
    busy.value = u
    error.value = ''
    try {
      const had = state.value!.feeds.map(f => f.id)
      state.value = await api({ op: 'feed_add', url: u, name })
      url.value = ''
      say(`Added ${state.value!.feeds.find(f => !had.includes(f.id))?.name}.`)
    } catch (x: any) {
      failed()
      error.value = x.message
    } finally {
      busy.value = ''
    }
  }
  const drop = async (id: number, name: string) => {
    if (
      await confirm({
        title: `Remove ${name}?`,
        text: 'Its items go too, also the ones you kept.',
        yes: 'Remove',
        danger: true,
      })
    )
      api({ op: 'feed_off', id }).then(s => {
        state.value = s
      }, fail)
  }

  return { url, error, busy, ideas, fitting, others, offers, add, addAll, noSite, drop }
}
export type Sites = ReturnType<typeof useSites>
