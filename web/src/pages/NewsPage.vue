<script setup lang="ts">
// News from sites you choose. Works without an AI; with one, it also says what fits you.
import { CheckCheck, Plus, RefreshCw, Sparkles, X } from '@lucide/vue'
import { computed, onMounted, onUnmounted, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import EmptyState from '@/components/EmptyState.vue'
import FilterBar from '@/components/FilterBar.vue'
import type { Worker } from '@/components/ModelSelect.vue'
import ModelSelect from '@/components/ModelSelect.vue'
import NewsRow from '@/components/NewsRow.vue'
import PageHeader from '@/components/PageHeader.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Field, FieldDescription, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import { Textarea } from '@/components/ui/textarea'
import { api } from '@/lib/api'
import type { News, NewsState } from '@/lib/news'
import { forYou, IDEAS } from '@/lib/news'
import { goTo } from '@/lib/route'
import { app, fail, say } from '@/lib/store'
import { confirm } from '@/lib/ui'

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
  timer = window.setInterval(() => {
    if (!document.hidden && !panel.value) get()
  }, 60000)
})
onUnmounted(() => clearInterval(timer))

const names = computed(() => Object.fromEntries((state.value?.feeds || []).map(f => [f.id, f.name])))
const fits = computed(() => state.value?.items.filter(forYou) || [])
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
      now.value === 'you' ? forYou(n) : now.value === 'kept' ? n.kept : now.value === 'new' ? !n.read : true,
    )
    .filter(n => !t || `${n.title} ${n.about} ${n.text} ${names.value[n.feed]}`.toLowerCase().includes(t))
})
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
const panel = ref('')
const url = ref('')
const error = ref('')
const busy = ref('')
const ideas = computed(() =>
  IDEAS.filter(i => !state.value?.feeds.some(f => f.name === i.name || f.url.replace(/^http:/, 'https:') === i.url)),
)
// What fits comes from your own words, so it also works without an AI.
const fitting = computed(() => ideas.value.filter(i => i.fits.test(state.value?.likes || '')))
const others = computed(() => ideas.value.filter(i => !fitting.value.includes(i)))
const offers = computed(() => fitting.value.length + (state.value?.sites.length || 0))
const openSites = () => {
  panel.value = 'sites'
  error.value = ''
}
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
    panel.value = 'sites'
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

/* what you like */
const likes = ref('')
const find = ref(false)
const block = ref('')
const worker = ref<Worker>({ host: '', model: '' })
const openTaste = () => {
  likes.value = state.value!.likes
  find.value = state.value!.find
  block.value = state.value!.block
  worker.value = state.value!.ai || { host: '', model: '' }
  panel.value = 'taste'
}
const saveTaste = () =>
  api({ op: 'news_set', ...worker.value, likes: likes.value, find: find.value, block: block.value }).then(s => {
    state.value = s
    panel.value = offers.value ? 'sites' : ''
    error.value = ''
    if (s.ai && s.waiting) say('Your AI starts the next time that computer is idle.')
  }, fail)
</script>

<template>
  <div class="grid gap-5">
    <PageHeader title="News" description="From sites you choose, without ads or tracking.">
      <template v-if="state?.feeds.length"
        ><Button variant="secondary" @click="openTaste"><Sparkles />What I like</Button
        ><Button @click="openSites"><Plus />Sites</Button></template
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
        <Button variant="ghost" @click="openTaste"><Sparkles />Pick by what I like</Button
        ><Button variant="ghost" @click="openSites"><Plus />Another site</Button>
      </div>
    </Section>
    <template v-else>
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
      <p v-if="offers">
        {{ offers }} more {{ offers === 1 ? 'site fits' : 'sites fit' }} what you like.
        <button type="button" class="underline" @click="openSites">See {{ offers === 1 ? 'it' : 'them' }}</button>
      </p>
      <p v-if="failed.length" class="text-destructive">
        Could not get new items from {{ failed.map(f => f.name).join(', ') }}.
        <button type="button" class="underline" @click="openSites">See why</button>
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
          <NewsRow
            v-for="n in list.slice(0, shown)"
            :key="n.id"
            :item="n"
            :site="names[n.feed]"
            @read="read(n, $event)"
            @keep="keep(n, $event)"
          />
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
        <Button v-if="list.length > shown" variant="ghost" class="mt-2" @click="shown += 40">Show more</Button>
      </Section>
    </template>

    <AppDialog
      v-if="panel === 'sites' && state"
      open
      title="Sites"
      description="Paste the address of a site. Its feed is found for you."
      @close="panel = ''"
    >
      <form class="flex items-start gap-2" novalidate @submit.prevent="add(url)">
        <Field :data-invalid="!!error || undefined" class="gap-1.5"
          ><FieldLabel for="site" class="sr-only">Address of a site</FieldLabel
          ><Input
            id="site"
            v-model="url"
            type="url"
            inputmode="url"
            placeholder="laravel-news.com"
            autocapitalize="none"
            autocomplete="off"
            spellcheck="false"
            :aria-invalid="!!error || undefined"
          /><FieldError v-if="error">{{ error }}</FieldError></Field
        >
        <Button type="submit" :disabled="!!busy || !url.trim()">{{ busy ? 'Looking…' : 'Add' }}</Button>
      </form>
      <section v-if="offers" class="grid gap-2">
        <div class="flex flex-wrap items-center justify-between gap-2">
          <h3 class="font-bold">For what you like</h3>
          <Button v-if="fitting.length > 1" type="button" size="sm" :disabled="!!busy" @click="addAll"
            ><Plus />{{ busy.startsWith('Adding ') ? busy : `Add these ${fitting.length}` }}</Button
          >
        </div>
        <div v-if="fitting.length" class="flex flex-wrap gap-2">
          <Button
            v-for="i in fitting"
            :key="i.url"
            type="button"
            size="sm"
            variant="secondary"
            :disabled="!!busy"
            :title="i.about"
            @click="add(i.url, i.name)"
            ><Plus />{{ i.name }}</Button
          >
        </div>
        <template v-if="state.sites.length">
          <p class="text-sm text-muted-foreground">Found for you, and its feed works.</p>
          <div class="divided">
            <Item v-for="s in state.sites" :key="s.id" size="sm" class="px-0"
              ><ItemContent class="min-w-0"
                ><ItemTitle class="text-base wrap-anywhere">{{ s.name }}</ItemTitle
                ><ItemDescription class="wrap-anywhere"
                  >For “{{ s.topic }}”, {{ s.url.replace(/^https?:\/\/(www\.)?/, '').split('/')[0]
                  }}<template v-if="s.about">. {{ s.about }}</template></ItemDescription
                ></ItemContent
              ><ItemActions
                ><Button
                  type="button"
                  size="sm"
                  variant="secondary"
                  :disabled="!!busy"
                  :aria-label="`Add ${s.name}`"
                  @click="add(s.url, s.name)"
                  >{{ busy === s.url ? 'Adding…' : 'Add' }}</Button
                ><Button type="button" size="icon" variant="ghost" :aria-label="`Not ${s.name}`" @click="noSite(s.id)"
                  ><X /></Button></ItemActions
            ></Item>
          </div>
        </template>
      </section>
      <h3 v-if="offers && state.feeds.length" class="-mb-2 font-bold">Sites you follow</h3>
      <div v-if="state.feeds.length" class="divided">
        <Item v-for="f in state.feeds" :key="f.id" size="sm" class="px-0"
          ><ItemContent class="min-w-0"
            ><ItemTitle class="text-base wrap-anywhere">{{ f.name }}</ItemTitle
            ><ItemDescription class="line-clamp-none wrap-anywhere" :class="f.error && 'text-destructive'">{{
              f.error
                ? `${f.error}. It is tried again every 15 minutes.`
                : !f.has
                  ? 'Nothing new there in the last three weeks.'
                  : f.url.replace(/^https?:\/\/(www\.)?/, '').replace(/\/$/, '')
            }}</ItemDescription></ItemContent
          ><ItemActions
            ><Button
              type="button"
              size="icon"
              variant="ghost"
              :aria-label="`Remove ${f.name}`"
              @click="drop(f.id, f.name)"
              ><X /></Button></ItemActions
        ></Item>
      </div>
      <section v-if="others.length" class="grid gap-2">
        <h3 class="font-bold">{{ offers ? 'Other ideas' : 'Ideas' }}</h3>
        <div class="flex flex-wrap gap-2">
          <Button
            v-for="i in others"
            :key="i.url"
            type="button"
            size="sm"
            variant="secondary"
            :disabled="!!busy"
            :title="i.about"
            @click="add(i.url, i.name)"
            ><Plus />{{ i.name }}</Button
          >
        </div>
      </section>
      <template #footer><Button type="button" variant="secondary" @click="panel = ''">Close</Button></template>
    </AppDialog>

    <AppDialog
      v-if="panel === 'taste'"
      open
      title="What I like"
      description="Your own AI reads each new item and picks what fits. Only the text of the news goes to that computer."
      @close="panel = ''"
    >
      <form id="taste" class="grid gap-5" @submit.prevent="saveTaste">
        <Field class="gap-1.5"
          ><FieldLabel for="likes">I like to read about</FieldLabel
          ><Textarea
            id="likes"
            v-model="likes"
            rows="3"
            maxlength="600"
            placeholder="Laravel, self-hosting, space games, working abroad"
          /><FieldDescription
            >In your own words, in English or Indonesian. Personal and work each have their own.</FieldDescription
          ></Field
        >
        <Field class="gap-1.5"
          ><FieldLabel for="block">Never show me</FieldLabel
          ><Textarea
            id="block"
            v-model="block"
            rows="2"
            maxlength="1000"
            placeholder="gambling, example.com"
          /><FieldDescription
            >Words and sites, with commas between them. This server takes them out before your AI or this page gets
            them.</FieldDescription
          ></Field
        >
        <label class="flex items-start gap-3"
          ><Checkbox v-model="find" class="mt-1" /><span class="min-w-0"
            >Look for new sites every week<span class="block text-sm text-muted-foreground"
              >This server searches for each of these subjects at Feedly, which then sees the subject and your server's
              address. It tests what it finds, your AI says what fits, and you decide what to add.</span
            ></span
          ></label
        >
        <ModelSelect id="news-model" :chosen="worker" @choose="worker = $event" />
        <p class="text-sm text-muted-foreground">
          Warnings about things you use, such as a security problem in Nextcloud, are found without the AI. What the AI
          may and may not do is under Settings.
        </p>
      </form>
      <template #footer
        ><Button type="submit" form="taste">Save</Button
        ><Button type="button" variant="secondary" @click="panel = ''">Cancel</Button></template
      >
    </AppDialog>
  </div>
</template>
