<script setup lang="ts">
// What the AI computers are busy with. Empty most of the time.
import { Loader2 } from '@lucide/vue'
import { Button } from '@/components/ui/button'
import { Item, ItemActions, ItemContent, ItemMedia, ItemTitle } from '@/components/ui/item'
import type { Job } from '@/lib/store'
import { app, cancelJob } from '@/lib/store'

const text = (j: Job) => (j.status === 'running' ? `${j.host} is working on` : app.helpers.find(h => h.host === j.host)?.online ? `Sending to ${j.host}:` : `Waiting until ${j.host} is back online:`) + ` “${j.label.length > 60 ? j.label.slice(0, 60) + '…' : j.label}”`
</script>

<template>
  <div v-if="app.jobs.length" class="mb-5 grid gap-2" role="status">
    <Item v-for="j in app.jobs" :key="j.id" variant="muted" size="sm">
      <ItemMedia><Loader2 class="size-5 animate-spin" /></ItemMedia>
      <ItemContent><ItemTitle class="text-base font-normal wrap-anywhere">{{ text(j) }}</ItemTitle></ItemContent>
      <ItemActions><Button size="sm" variant="ghost" @click="cancelJob(j.id)">Cancel</Button></ItemActions>
    </Item>
  </div>
</template>
