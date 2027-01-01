<script setup lang="ts">
// One item in any list: optional button or picture, name, one line of detail, and its state.
import type { Row } from '@/lib/model'
import { computed } from 'vue'
import Art from '@/components/Art.vue'
import DoneButton from '@/components/DoneButton.vue'
import StatusBadge from '@/components/StatusBadge.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Item, ItemActions, ItemContent, ItemDescription, ItemMedia, ItemTitle } from '@/components/ui/item'
import { AREAS, cap, endText, isDone, isTermed, LINES, repeats, stateOf, TYPE_NAME, when } from '@/lib/model'
import { addressesOf, purposeOf, schedule } from '@/lib/purpose'
import { openItem } from '@/lib/route'
import { app, checkKey, isHere, nameOf, renew, sideOf, toggleDone } from '@/lib/store'

const props = withDefaults(
  defineProps<{
    item: Row
    tick?: boolean
    picture?: boolean
    showType?: boolean
    hideLine?: boolean
    place?: boolean
    showSide?: boolean
  }>(),
  { showSide: false, place: false, tick: false, picture: false, showType: false, hideLine: false },
)
const detail = computed(() => {
  const v = props.item
  const on = nameOf(v.asset)
  const steps = v.steps?.length ? `${v.steps.filter((s: any) => s.d).length} of ${v.steps.length} steps` : ''
  const parts =
    v.t === 'quest'
      ? [!props.hideLine && LINES[v.line], steps]
      : v.t === 'upkeep'
        ? [
            !v.name.includes(on) && on,
            repeats(v.every),
            v.kind === 'renewal' && v.due && when(v.due) !== v.due && when(v.due).toLowerCase(),
          ]
        : v.t === 'service'
          ? [
              purposeOf(v) || cap(v.kind),
              schedule(v.schedule).replace(/^[AEO](?=[a-z])/, x => x.toLowerCase()),
              v.last && `last ran ${v.last}`,
            ]
          : v.t === 'key'
            ? [
                'SSH key',
                v.pub.split(' ')[0].replace(/^ssh-/, ''),
                !v.name.includes(on) && on,
                v.every && 'replace ' + repeats(v.every),
              ]
            : [
                v.kind === 'license' ? 'Licence' : cap(v.kind),
                v.where,
                isTermed(v) &&
                  (endText(v) ||
                    ({ auto: 'renews by itself', manual: 'renewed by hand' } as Record<string, string>)[v.term]),
              ]
  return [props.showType && cap(TYPE_NAME[v.t]), ...parts].filter(Boolean).join(', ')
})
// What is not a task has no tick. When its date is near or missing, it gets a button instead.
const action = computed((): { text: string; run: () => void } | null => {
  const v = props.item
  const id = v.id
  const state = stateOf(v)
  if (!props.tick || state === 'ok' || !(v.t === 'key' || isTermed(v))) return null
  if (state === 'ask') return { text: 'Set date', run: () => openItem(id, 'edit') }
  if (v.t === 'key') return { text: 'Checked', run: () => checkKey(id) }
  if (v.term === 'auto') return null
  return v.every && v.term !== 'ends'
    ? { text: 'Renewed', run: () => renew(id) }
    : { text: 'New date', run: () => openItem(id, 'edit') }
})
// Where a service runs and how to reach it: second, because its purpose is what you look for.
const place = computed(() => {
  const v = props.item
  if (v.t !== 'service') return ''
  const at = addressesOf(v, app.items[v.asset] as any)
  const more = at.length > 3 ? `and ${at.length - 3} more` : ''
  return [props.place && (nameOf(v.asset) || 'Not linked to a machine'), ...at.slice(0, 3), more]
    .filter(Boolean)
    .join(', ')
})
</script>

<template>
  <Item size="sm" class="relative flex-nowrap px-2 py-1.5 hover:bg-accent/40">
    <DoneButton
      v-if="tick && ['quest', 'upkeep'].includes(item.t)"
      class="relative z-1"
      :done="isDone(item) || !!item.closed"
      :label="`${isDone(item) || item.closed ? 'Reopen' : 'Complete'} ${item.name}`"
      @click="toggleDone(item.id)"
    />
    <ItemMedia v-else-if="picture" class="w-11 justify-center"
      ><Art :name="item.t === 'key' ? 'system' : item.kind || 'license'" class="h-9 w-11"
    /></ItemMedia>
    <ItemContent class="min-w-0 gap-0 py-1">
      <ItemTitle class="text-base font-normal">
        <!-- the name is the button; its ::after covers the row, so the whole row can be pressed -->
        <button
          type="button"
          class="text-left outline-none wrap-anywhere after:absolute after:inset-0 after:rounded-md focus-visible:after:ring-3 focus-visible:after:ring-ring/50"
          @click="openItem(item.id)"
        >
          {{ item.name }}
        </button>
      </ItemTitle>
      <ItemDescription v-if="detail" class="line-clamp-none text-wrap">{{ detail }}</ItemDescription>
      <ItemDescription v-if="place" class="line-clamp-none text-xs text-wrap wrap-anywhere">{{
        place
      }}</ItemDescription>
    </ItemContent>
    <Badge v-if="showSide && !isHere(item)" variant="outline">{{ AREAS[sideOf(item) || 'personal'] }}</Badge>
    <ItemActions class="max-sm:flex-col max-sm:items-end"
      ><slot><StatusBadge :item="item" /></slot
      ><Button
        v-if="action"
        size="sm"
        variant="secondary"
        class="relative z-1"
        :aria-label="`${action.text}: ${item.name}`"
        @click="action.run"
        >{{ action.text }}</Button
      ></ItemActions
    >
  </Item>
</template>
