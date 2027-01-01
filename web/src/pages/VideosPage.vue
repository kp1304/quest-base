<script setup lang="ts">
// Fetch a video from another site, straight to this device. See grab.php and system/video.py.
import { ClipboardPaste, Download, Music, Search as SearchIcon, Video } from '@lucide/vue'
import { computed, onMounted, onUnmounted, ref } from 'vue'
import CopyField from '@/components/CopyField.vue'
import EmptyState from '@/components/EmptyState.vue'
import Meter from '@/components/Meter.vue'
import PageHeader from '@/components/PageHeader.vue'
import Section from '@/components/Section.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { Item, ItemActions, ItemContent, ItemDescription, ItemMedia, ItemTitle } from '@/components/ui/item'
import { api } from '@/lib/api'
import { sizeText } from '@/lib/files'
import { SERVER } from '@/lib/route'
import { app, fail } from '@/lib/store'

interface Choice {
  id: string
  height?: number
  fps?: number
  size: number
  easy: boolean
}
interface Found {
  title: string
  by: string
  site: string
  seconds: number
  picture: string
  choices: Choice[]
}
interface Grab {
  id: string
  title: string
  what: string
  sent: number
  size: number
  state: string
  error: string
}

const on = ref<boolean>()
const version = ref('')
onMounted(() => {
  if (app.mode === 'server')
    api({ op: 'grab' }).then(j => {
      on.value = j.on
      version.value = j.version
    }, fail)
})

const url = ref('')
const error = ref('')
const busy = ref(false)
const found = ref<Found>()
const from = ref('')
const canPaste = !!navigator.clipboard?.readText
const look = async () => {
  // A shared text often has words around the address.
  const u =
    /https?:\/\/\S+/i.exec(url.value)?.[0] ||
    (/^[\w-]+(\.[\w-]+)+\/\S+$/.test(url.value.trim()) ? `https://${url.value.trim()}` : '')
  if (!u) return void (error.value = 'Paste the address of a page with a video.')
  url.value = u
  error.value = ''
  found.value = undefined
  busy.value = true
  try {
    found.value = await api({ op: 'grab_look', url: u })
    from.value = u
  } catch (x: any) {
    error.value = x.message
  } finally {
    busy.value = false
  }
}
const paste = async () => {
  try {
    url.value = await navigator.clipboard.readText()
    look()
  } catch {
    error.value = 'This browser does not let the page read what you copied. Paste it yourself.'
  }
}

const long = (s: number) =>
  [
    s >= 3600 && Math.floor(s / 3600),
    String(Math.floor(s / 60) % 60).padStart(s >= 3600 ? 2 : 1, '0'),
    String(s % 60).padStart(2, '0'),
  ]
    .filter(x => x !== false)
    .join(':')
const NAMES: Record<string, string> = { mp3: 'Sound only, MP3', m4a: 'Sound only, as it is' }
const nameOf = (c: Choice) =>
  NAMES[c.id] || (c.height ? `${c.height}p${(c.fps || 0) > 30 ? `, ${c.fps} frames a second` : ''}` : 'The video')
const hint = (c: Choice) =>
  [
    NAMES[c.id]
      ? ''
      : c.height! >= 2160
        ? '4K'
        : c.height! >= 1080
          ? 'Sharp'
          : c.height! >= 720
            ? 'Good on a phone'
            : c.height
              ? 'Small'
              : '',
    c.size && `about ${sizeText(c.size)}`,
  ]
    .filter(Boolean)
    .join(', ')
/* the best one that plays everywhere is the one most people want */
const best = computed(
  () => found.value?.choices.find(c => c.easy && c.height && c.height <= 1080)?.id || found.value?.choices[0]?.id,
)

/* what is on its way to this device */
const grabs = ref<Grab[]>([])
const start = (c: Choice) => {
  const id = [...crypto.getRandomValues(new Uint8Array(8))].map(b => b.toString(16).padStart(2, '0')).join('')
  grabs.value.unshift({
    id,
    title: found.value!.title,
    what: nameOf(c),
    sent: 0,
    size: c.size,
    state: 'waiting',
    error: '',
  })
  const a = document.createElement('a')
  a.href = `${SERVER}/grab.php?` + new URLSearchParams({ id, want: c.id, url: from.value })
  a.download = ''
  document.body.append(a)
  a.click()
  a.remove()
}
const live = (g: Grab) => ['waiting', 'running'].includes(g.state)
const timer = window.setInterval(() => {
  if (!document.hidden)
    for (const g of grabs.value.filter(live))
      api({ op: 'grab_state', id: g.id }).then(
        j => {
          Object.assign(g, j, { size: j.size || g.size })
        },
        () => {},
      )
}, 2000)
onUnmounted(() => clearInterval(timer))
const stateText = (g: Grab) =>
  (
    ({
      waiting: 'Asking the site for it. This can take half a minute',
      running: `${sizeText(g.sent)}${g.size ? ` of about ${sizeText(g.size)}` : ''} on its way to this device`,
      done: `Done, ${sizeText(g.sent)}`,
      stopped: 'Stopped',
    }) as Record<string, string>
  )[g.state] || g.error
</script>

<template>
  <div class="grid gap-5">
    <PageHeader
      title="Videos"
      description="From YouTube and many other sites, straight to the device you are holding. Your server keeps nothing."
    />
    <EmptyState
      v-if="app.mode !== 'server'"
      art="screen"
      title="Videos need your own server"
      text="Open Quest base on your server to fetch them."
    />
    <Section
      v-else-if="on === false"
      title="Switch it on once"
      description="It needs yt-dlp on your server. This fetches it, and keeps it up to date every day."
    >
      <div class="grid gap-3 px-2">
        <CopyField
          label="Paste this on your server"
          text="curl -fsSLO https://raw.githubusercontent.com/kp1304/quest-base/main/quest-install.sh && sudo bash quest-install.sh videos"
        />
        <p class="text-sm text-muted-foreground">
          It runs as a separate user that cannot reach your data or your home network. Run the same command again to
          turn it off.
        </p>
      </div>
    </Section>
    <template v-else-if="on">
      <form class="flex flex-wrap items-start gap-2" novalidate @submit.prevent="look">
        <Field class="min-w-0 flex-1 basis-64 gap-1.5" :data-invalid="!!error || undefined"
          ><FieldLabel for="video-url" class="sr-only">Address of the video</FieldLabel
          ><Input
            id="video-url"
            v-model="url"
            type="url"
            inputmode="url"
            placeholder="Paste the address of a video"
            autocapitalize="none"
            autocomplete="off"
            spellcheck="false"
            :aria-invalid="!!error || undefined"
          /><FieldError v-if="error">{{ error }}</FieldError></Field
        >
        <Button v-if="canPaste && !url" type="button" variant="secondary" @click="paste"
          ><ClipboardPaste />Paste</Button
        >
        <Button type="submit" :disabled="busy"><SearchIcon />{{ busy ? 'Looking…' : 'Look it up' }}</Button>
      </form>
      <p v-if="busy" role="status" class="text-muted-foreground">
        Asking the site which qualities it has. This takes a few seconds.
      </p>

      <Section v-if="grabs.length" title="To this device">
        <div class="divided">
          <Item v-for="g in grabs" :key="g.id" size="sm" class="px-2"
            ><ItemContent class="min-w-0"
              ><ItemTitle class="text-base wrap-anywhere">{{ g.title }}</ItemTitle
              ><ItemDescription
                class="line-clamp-none"
                role="status"
                :class="g.state === 'failed' && 'text-destructive'"
                >{{ g.what }}. {{ stateText(g) }}</ItemDescription
              ><Meter
                v-if="g.state === 'running' && g.size"
                class="mt-1"
                :value="Math.min(99, (g.sent / g.size) * 100)"
                :label="`Sent of ${g.title}`" /></ItemContent
          ></Item>
        </div>
        <p v-if="grabs.some(live)" class="mt-2 px-2 text-sm text-muted-foreground">
          Your browser saves it, usually in Downloads. You can leave this page; the download goes on.
        </p>
      </Section>

      <Section
        v-if="found"
        :title="found.title"
        :description="
          [found.by, found.seconds && long(found.seconds), !/generic|html5/i.test(found.site) && found.site]
            .filter(Boolean)
            .join(', ')
        "
      >
        <div class="grid items-start gap-5 px-2 md:grid-cols-[minmax(0,18rem)_1fr]">
          <img
            v-if="found.picture"
            :src="found.picture"
            alt=""
            class="aspect-video w-full max-w-sm rounded-lg object-cover"
          />
          <div class="divided min-w-0" :class="!found.picture && 'md:col-span-2'">
            <Item v-for="c in found.choices" :key="c.id" size="sm" class="flex-nowrap px-0">
              <ItemMedia
                ><component :is="NAMES[c.id] ? Music : Video" class="size-5 text-muted-foreground"
              /></ItemMedia>
              <ItemContent class="min-w-0"
                ><ItemTitle class="flex-wrap text-base"
                  >{{ nameOf(c) }}<Badge v-if="c.id === best" variant="success">Best pick</Badge
                  ><Badge v-if="!c.easy" variant="secondary">Not on every device</Badge></ItemTitle
                ><ItemDescription v-if="hint(c)">{{ hint(c) }}</ItemDescription></ItemContent
              >
              <ItemActions
                ><Button
                  size="sm"
                  :variant="c.id === best ? 'default' : 'secondary'"
                  :aria-label="`Download, ${nameOf(c)}`"
                  @click="start(c)"
                  ><Download />Download</Button
                ></ItemActions
              >
            </Item>
          </div>
        </div>
      </Section>
      <p v-if="version" class="text-sm text-muted-foreground">
        yt-dlp {{ version }}. Fetch only what you are allowed to keep.
      </p>
    </template>
    <p v-else class="text-muted-foreground">One moment…</p>
  </div>
</template>
