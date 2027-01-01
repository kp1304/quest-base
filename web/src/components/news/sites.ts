// The sites the news comes from: adding, removing, and which ones fit what you like.
import type { Ref } from 'vue'
import { computed, ref } from 'vue'
import { api } from '@/lib/api'
import type { NewsState } from '@/lib/news'
import { IDEAS, isIdea } from '@/lib/news'
import { fail, say } from '@/lib/store'
import { confirm } from '@/lib/ui'

/** `failed` is called when a site could not be added, so the page can open the list that says why. */
export const useSites = (state: Ref<NewsState | undefined>, failed: () => void) => {
  const url = ref('')
  const error = ref('')
  /** The address that is being added, or how far "Add these" is. */
  const busy = ref('')
  const ideas = computed(() => IDEAS.filter(i => !state.value?.feeds.some(f => isIdea(f, i))))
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
    if (missed.length) failed()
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
  /** One box for both: something with a dot and no spaces is an address, the rest is a subject. */
  const isAddress = (t: string) => /^\S+\.\S+$/.test(t.trim())
  const addOrFind = async () => {
    const t = url.value.trim()
    if (!t || busy.value) return
    if (isAddress(t)) return add(t)
    busy.value = t
    error.value = ''
    try {
      state.value = await api({ op: 'site_search', topic: t })
      url.value = ''
    } catch (x: any) {
      error.value = x.message
    } finally {
      busy.value = ''
    }
  }
  /** "Find sites for me". The first time it says what will happen, because the subjects leave your server. */
  const findNow = async () => {
    if (!state.value) return
    const first = !state.value.find
    if (
      first &&
      !(await confirm({
        title: 'Find sites for what you like?',
        text: 'Your own AI turns your subjects into search words. Your server searches for those at Feedly, tests what it finds, and your AI picks what fits. Feedly sees the words and the address of your server. It looks again every week, and nothing is added until you press Add.',
        yes: 'Find sites',
      }))
    )
      return
    return api({ op: 'find_now' }).then(s => {
      state.value = s
      say(
        s.ai
          ? 'Looking. This takes a few minutes, and you can leave this page.'
          : 'Looking, without an AI to pick. You can choose one under What I like.',
      )
    }, fail)
  }
  /** One line about how far that is, or nothing when it is done. */
  const progress = computed(() => {
    const s = state.value
    if (!s?.find) return ''
    const { words, search, test, ai } = s.left
    if (s.asked && words) return `Your AI on ${s.ai?.host} thinks of words to search for.`
    if (s.asked && (search || test))
      return `Looking for sites: ${[search && `${search} subjects to search`, test && `${test} sites to test`].filter(Boolean).join(', ')}.`
    return ai
      ? `${ai} ${ai === 1 ? 'site that was found waits' : 'sites that were found wait'} for your AI on ${s.ai?.host}.`
      : ''
  })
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

  return { url, error, busy, ideas, fitting, others, offers, add, addAll, addOrFind, findNow, progress, noSite, drop }
}
export type Sites = ReturnType<typeof useSites>
