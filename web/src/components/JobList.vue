<script setup lang="ts">
// What the AI computers are busy with. Empty most of the time.
import { Loader2, Sparkles } from '@lucide/vue'
import { Button } from '@/components/ui/button'
import { Item, ItemActions, ItemContent, ItemMedia, ItemTitle } from '@/components/ui/item'
import type { Job } from '@/lib/store'
import { app, cancelJob, openReview } from '@/lib/store'

const HOLD: Record<string, string> = { game: 'Waiting until you stop playing on', hot: 'Waiting for it to cool down:' }
const held = (j: Job) => {
  const h = app.helpers.find(x => x.host === j.host)
  return h?.online && h.hold && HOLD[h.hold] ? `${HOLD[h.hold]} ${j.host},` : ''
}
const text = (j: Job) =>
  (j.status === 'done'
    ? 'Ready for you to check:'
    : j.status === 'running'
      ? `${j.host} is working on`
      : held(j)
        ? held(j)
        : app.helpers.find(h => h.host === j.host)?.online
          ? `Sending to ${j.host}:`
          : `Waiting until ${j.host} is back online:`) +
  ` “${j.label.length > 60 ? j.label.slice(0, 60) + '…' : j.label}”`
</script>

<template>
  <div v-if="app.jobs.length" class="mb-5 grid gap-2" role="status">
    <Item v-for="j in app.jobs" :key="j.id" variant="muted" size="sm">
      <ItemMedia
        ><Sparkles v-if="j.status === 'done'" class="size-5" /><Loader2 v-else class="size-5 animate-spin"
      /></ItemMedia>
      <ItemContent
        ><ItemTitle class="text-base font-normal wrap-anywhere">{{ text(j) }}</ItemTitle></ItemContent
      >
      <ItemActions
        ><Button v-if="j.status === 'done'" size="sm" @click="openReview(j)">Check</Button
        ><Button size="sm" variant="ghost" @click="cancelJob(j.id)">{{
          j.status === 'done' ? 'Discard' : 'Cancel'
        }}</Button></ItemActions
      >
    </Item>
  </div>
</template>
