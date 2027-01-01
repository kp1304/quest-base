<script setup lang="ts">
// One app on My day, unfolded: what it and each site or window in it counts as, and the name it is shown with.
import { computed } from 'vue'
import { Button } from '@/components/ui/button'
import { Input } from '@/components/ui/input'
import { NativeSelect } from '@/components/ui/native-select'
import type { AppRow } from '@/lib/day'
import { GROUPS, groupOf, inside, ruleOf, span } from '@/lib/day'
import { clean, hash } from '@/lib/model'
import { change, rules } from '@/lib/store'

const props = defineProps<{ app: AppRow }>()

interface Line {
  name: string
  seconds: number
  /** The app itself, and not something in it. */
  whole: boolean
  about: string
  /** What it counts as without a rule of yours. */
  now: string
  pages: AppRow['titles']
  channels: { name: string; seconds: number }[]
}
/** First the app as a whole, then its websites, or its windows when it is not a browser. */
const lines = computed((): Line[] => {
  const { app, seconds, sites, titles } = props.app
  const nothing = { about: '', now: '', pages: [], channels: [] }
  return [
    { ...nothing, name: app, seconds, whole: true },
    ...(sites.length
      ? sites.map(s => ({ ...s, whole: false, about: '', now: s.group }))
      : titles.map(t => ({
          ...nothing,
          name: t.name,
          seconds: t.seconds,
          whole: false,
          about: t.about,
          now: groupOf(t.one, rules.value),
        }))),
  ]
})

/** Keeps a rule for this name. A rule that says nothing any more is removed. */
const setRule = (name: string, whole: boolean, to: { group?: string; label?: string }, message: string) => {
  const old = ruleOf(rules.value, name, whole)
  const n = { group: old?.group || '', label: old?.label || '', ...to }
  change(
    [
      [
        old?.id || 'app-' + hash((whole ? 'app:' : '') + name.toLowerCase()),
        n.group || n.label ? clean('app', { name, whole, ...n }) : null,
      ],
    ],
    message,
  )
}
const setGroup = (name: string, whole: boolean, group: string) =>
  setRule(
    name,
    whole,
    { group },
    group ? `${name} now counts as ${GROUPS[group].name}, on every day.` : `${name} is sorted automatically again.`,
  )
const rename = (app: string, to: string) => {
  const label = to.trim() === app ? '' : to.trim()
  if (label !== (ruleOf(rules.value, app, true)?.label || ''))
    setRule(app, true, { label }, label ? `${app} is now called ${label}.` : `${app} has its own name again.`)
}
</script>

<template>
  <div class="mt-3 grid gap-2">
    <div
      v-for="x in lines"
      :key="x.name + x.whole"
      class="grid grid-cols-[1fr_auto] items-start gap-x-3 gap-y-1 text-sm"
    >
      <span class="min-w-0 self-center wrap-anywhere"
        >{{ x.whole ? `All of ${app.name}` : x.name }}
        <span class="text-muted-foreground"
          >{{ span(x.seconds) }}<template v-if="x.about">, {{ x.about }}</template></span
        ></span
      >
      <NativeSelect
        :model-value="ruleOf(rules, x.name, x.whole)?.group || ''"
        :aria-label="`What ${x.whole ? app.name : x.name} is for`"
        class="h-9 py-0 text-sm"
        @update:model-value="setGroup(x.name, x.whole, String($event || ''))"
        ><option value="">{{ x.whole ? 'Automatic' : GROUPS[x.now].name }}</option>
        <option v-for="(g, k) in GROUPS" :key="k" :value="k">{{ g.name }}</option></NativeSelect
      >
      <p v-if="x.channels.length > 1" class="col-span-2 text-muted-foreground wrap-anywhere">
        Channels: {{ inside(x.channels) }}
      </p>
      <ul v-if="x.pages.length" class="col-span-2 mb-1 grid gap-1 border-l-2 pl-3 text-muted-foreground">
        <li v-for="t in x.pages" :key="t.name" class="wrap-anywhere">
          <span class="text-foreground">{{ t.name }}</span> {{ span(t.seconds)
          }}<template v-if="t.channel">, by {{ t.channel }}</template
          ><template v-if="t.about">, {{ t.about }}</template>
        </li>
      </ul>
    </div>
    <form class="grid gap-1.5" @submit.prevent="rename(app.app, ($event.target as HTMLFormElement).shown.value)">
      <label :for="'shown-' + app.app" class="text-sm"
        >Name shown
        <span v-if="[...app.raw].join() !== app.name" class="text-muted-foreground wrap-anywhere"
          >({{ [...app.raw].join(', ') }})</span
        ></label
      >
      <div class="flex gap-2">
        <Input
          :id="'shown-' + app.app"
          :key="app.name"
          name="shown"
          :default-value="app.name"
          :placeholder="app.app"
          maxlength="60"
          autocomplete="off"
        /><Button type="submit" variant="secondary">Save</Button>
      </div>
    </form>
    <p v-if="!app.titles.length" class="text-sm text-muted-foreground">
      This computer does not send window names. Turn that on under App time.
    </p>
  </div>
</template>
