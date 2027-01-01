<script setup lang="ts">
// News from sites you choose. Works without an AI; with one, it also says what fits you.
import { CheckCheck, ChevronDown, Plus, RefreshCw, Search, Sparkles } from '@lucide/vue'
import { computed, onMounted, onUnmounted, ref } from 'vue'
import NewsSitesDialog from '@/components/dialogs/NewsSitesDialog.vue'
import NewsTasteDialog from '@/components/dialogs/NewsTasteDialog.vue'
import EmptyState from '@/components/EmptyState.vue'
import FilterBar from '@/components/FilterBar.vue'
import { useSites } from '@/components/news/sites'
import NewsRound from '@/components/news/NewsRound.vue'
import NewsRow from '@/components/NewsRow.vue'
import PageHeader from '@/components/PageHeader.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import { api } from '@/lib/api'
import type { News, NewsState, Source } from '@/lib/news'
import { forYouIn, rows } from '@/lib/news'
import { goTo } from '@/lib/route'
import { app, fail } from '@/lib/store'

const state = ref<NewsState>()
const filter = ref('')
const search = ref('')
const shown = ref(40)
const get = (more: Record<string, any> = {}) =>
  api({ op: 'news', ...more }).then(s => {
    state.value = s
  }, fail)
let timer = 0
onMounted(async () => {
  if (app.mode !== 'server') return
  await get()
  await get({ fresh: true })
  let tick = 0
  timer = window.setInterval(() => {
    // Every minute, and more often while you wait for a search.
    if (
      ++tick % (progress.value || state.value?.round.asked ? 1 : 12) === 0 &&
      !document.hidden &&
      !panel.value &&
      !busy.value
    )
      get()
  }, 5000)
})
onUnmounted(() => clearInterval(timer))

const names = computed(() => Object.fromEntries((state.value?.feeds || []).map(f => [f.id, f.name])))
const forYou = computed(() => forYouIn(state.value))
const fits = computed(() => state.value?.items.filter(forYou.value) || [])
// "For you" is where you start once there is something in it.
const now = computed(() => filter.value || (fits.value.some(n => !n.read) ? 'you' : 'all'))
const pick = (f: string) => {
  filter.value = f
  shown.value = 40
}
const list = computed(() => {
  const t = search.value.trim().toLowerCase()
  return (state.value?.items || [])
    .filter(n =>
      now.value === 'you' ? forYou.value(n) : now.value === 'kept' ? n.kept : now.value === 'new' ? !n.read : true,
    )
    .filter(n => !t || `${n.title} ${n.about} ${n.text} ${names.value[n.feed]}`.toLowerCase().includes(t))
})
/** The days of which you opened everything from a site. */
const opened = ref(new Set<string>())
// When you search or look at what you kept, nothing is left out.
const lines = computed(() =>
  search.value.trim() || now.value === 'kept' ? list.value.map(item => ({ item })) : rows(list.value, opened.value),
)
const unread = computed(() => state.value?.items.filter(n => !n.read).length || 0)
const read = (n: News, on: boolean) => {
  if (!!n.read === on) return
  n.read = +on
  api({ op: 'news_read', id: n.id, on }).catch(fail)
}
const keep = (n: News, on: boolean) => {
  n.kept = +on
  api({ op: 'news_keep', id: n.id, on }).catch(fail)
}
/** A source in the round-up is often also in the list. */
const readSource = (s: Source) => {
  s.read = 1
  const n = state.value!.items.find(i => i.id === s.id)
  if (n) n.read = 1
  api({ op: 'news_read', id: s.id, on: true }).catch(fail)
}
const roundNow = () =>
  api({ op: 'round_now' }).then(s => {
    state.value = s
  }, fail)
const readAll = () => {
  const id = Math.max(...state.value!.items.map(n => n.id))
  state.value!.items.forEach(n => {
    n.read = 1
  })
  api({ op: 'news_read', id, all: true }).catch(fail)
}

/* the sites */
const looking = ref(false)
const failed = computed(() => state.value?.feeds.filter(f => f.error) || [])
const lookNow = async () => {
  looking.value = true
  await get({ fresh: true, now: true })
  looking.value = false
}
/** Which window is open: sites, taste or none. */
const panel = ref<'' | 'sites' | 'taste'>('')
const openSites = () => {
  panel.value = 'sites'
}
const sites = useSites(state, openSites)
const { ideas, fitting, offers, busy, error, add, addAll, findNow, progress } = sites
const showSites = () => {
  openSites()
  error.value = ''
}

/* what you like */
const saved = (s: NewsState) => {
  state.value = s
  panel.value = offers.value ? 'sites' : '' // new words can bring new sites
  error.value = ''
}
</script>

<template>
  <div class="grid gap-5">
    <PageHeader title="News" description="From sites you choose, without ads or tracking.">
      <template v-if="state?.feeds.length"
        ><Button variant="secondary" @click="panel = 'taste'"><Sparkles />What I like</Button
        ><Button variant="secondary" @click="showSites"><Plus />Sites</Button
        ><Button :disabled="state.asked && !!progress" @click="state.likes ? findNow() : (panel = 'taste')"
          ><Search />Find sites for me</Button
        ></template
      >
    </PageHeader>
    <EmptyState
      v-if="app.mode !== 'server'"
      art="domain"
      title="News needs your own server"
      text="Open Quest base on your server to follow sites."
    />
    <p v-else-if="!state" class="text-muted-foreground">Opening the news…</p>
    <Section
      v-else-if="!state.feeds.length"
      title="Pick a few sites to start"
      description="Your server looks at them once an hour. You can add any site with a news feed."
    >
      <div class="divided">
        <Item v-for="i in ideas" :key="i.url" size="sm" class="px-2"
          ><ItemContent
            ><ItemTitle class="text-base">{{ i.name }}</ItemTitle
            ><ItemDescription>{{ i.about }}</ItemDescription></ItemContent
          ><ItemActions
            ><Button
              size="sm"
              variant="secondary"
              :disabled="!!busy"
              :aria-label="`Add ${i.name}`"
              @click="add(i.url, i.name)"
              >{{ busy === i.url ? 'Adding…' : 'Add' }}</Button
            ></ItemActions
          ></Item
        >
      </div>
      <div class="mt-3 flex flex-wrap gap-2">
        <Button variant="ghost" @click="panel = 'taste'"><Sparkles />Pick by what I like</Button
        ><Button variant="ghost" @click="showSites"><Plus />Another site</Button>
      </div>
    </Section>
    <template v-else>
      <NewsRound :state="state" @make="roundNow" @read="readSource" @setup="panel = 'taste'" />
      <div class="flex flex-wrap items-center justify-between gap-3">
        <FilterBar
          v-model:search="search"
          :filter="now"
          :options="[
            ...(fits.length ? ([['you', 'For you']] as [string, string][]) : []),
            ['all', 'All'],
            ['new', 'Unread'],
            ['kept', 'Kept'],
          ]"
          @update:filter="pick"
        />
        <div class="flex flex-wrap gap-2">
          <Button variant="ghost" :disabled="looking" @click="lookNow"
            ><RefreshCw />{{ looking ? 'Looking…' : 'Look now' }}</Button
          ><Button v-if="unread" variant="ghost" @click="readAll"><CheckCheck />Mark all as read</Button>
        </div>
      </div>
      <p v-if="progress" role="status" class="text-muted-foreground">{{ progress }}</p>
      <div
        v-if="offers"
        class="flex flex-wrap items-center justify-between gap-3 rounded-lg border-2 border-border p-3"
      >
        <p>
          <b>{{ offers }} more {{ offers === 1 ? 'site fits' : 'sites fit' }} what you like.</b> News only comes from
          sites you add.
        </p>
        <div class="flex flex-wrap gap-2">
          <Button v-if="fitting.length > 1" :disabled="!!busy" @click="addAll"
            ><Plus />{{
              busy || `Add ${fitting.length === offers ? 'them all' : `the best ${fitting.length}`}`
            }}</Button
          ><Button variant="secondary" @click="showSites">Look at {{ offers === 1 ? 'it' : 'them' }}</Button>
        </div>
      </div>
      <p v-else-if="!state.likes">
        News only comes from sites you add.
        <button type="button" class="underline" @click="panel = 'taste'">Write what you like</button>, and sites for it
        show up here.
      </p>
      <p v-if="failed.length" class="text-destructive">
        Could not get new items from {{ failed.map(f => f.name).join(', ') }}.
        <button type="button" class="underline" @click="showSites">See why</button>
      </p>
      <p v-if="state.ai && !state.on" class="text-muted-foreground">
        Your AI is switched off, so new items are not looked at.
        <button type="button" class="underline" @click="goTo('settings')">Open Settings</button>
      </p>
      <p v-else-if="state.ai && state.waiting" class="text-sm text-muted-foreground">
        {{ state.waiting }} {{ state.waiting === 1 ? 'item waits' : 'items wait' }} for your AI. It works while
        {{ state.ai.host }} is idle.
      </p>
      <Section :title="now === 'you' ? 'For you' : now === 'kept' ? 'Kept' : now === 'new' ? 'Unread' : 'Everything'">
        <div v-if="list.length" class="divided">
          <template v-for="r in lines.slice(0, shown)" :key="'item' in r ? r.item.id : r.key">
            <NewsRow
              v-if="'item' in r"
              :item="r.item"
              :site="names[r.item.feed]"
              @read="read(r.item, $event)"
              @keep="keep(r.item, $event)"
            />
            <div v-else class="py-1">
              <Button variant="ghost" size="sm" @click="opened.add(r.key)"
                ><ChevronDown />{{ r.more }} more from {{ names[r.feed] }}</Button
              >
            </div>
          </template>
        </div>
        <p v-else class="px-2 py-3 text-muted-foreground">
          {{
            search
              ? 'Nothing found.'
              : now === 'kept'
                ? 'Keep an item with its menu, and it stays here.'
                : 'Nothing new.'
          }}
        </p>
        <Button v-if="lines.length > shown" variant="ghost" class="mt-2" @click="shown += 40">Show more</Button>
      </Section>
    </template>

    <NewsSitesDialog v-if="panel === 'sites' && state" :state="state" :sites="sites" @close="panel = ''" />
    <NewsTasteDialog v-if="panel === 'taste' && state" :state="state" @close="panel = ''" @saved="saved" />
  </div>
</template>
