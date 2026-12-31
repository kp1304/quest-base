<script setup lang="ts">
// The one place that decides what colour a state gets.
import type { Item } from '@/lib/model'
import { computed } from 'vue'
import { Badge } from '@/components/ui/badge'
import { dateOf, endOf, isDone, isTermed, stateOf, STATES, when } from '@/lib/model'

const props = defineProps<{ item: Item }>()
const badge = computed((): { text: string, variant: 'secondary' | 'destructive' | 'warning' | 'success' } | null => {
  const v = props.item
  if (v.t === 'service') return v.off ? { text: 'Off on purpose', variant: 'secondary' } : { text: STATES[v.state] || 'Unknown', variant: v.state === 'running' ? 'success' : v.state ? 'destructive' : 'secondary' }
  if (v.closed) return { text: 'Closed', variant: 'secondary' }
  if (v.t === 'quest' && isDone(v)) return { text: 'Completed', variant: 'success' }
  const colour = ({ late: 'destructive', soon: 'warning', ask: 'secondary', ok: 'secondary' } as const)[stateOf(v)]
  if (isTermed(v)) return v.term === 'perpetual' ? { text: 'Perpetual', variant: 'success' } : { text: endOf(v) || 'No date yet', variant: colour }
  if (v.t === 'key') return v.every ? { text: dateOf(v) || 'Set a date', variant: colour } : null
  if (v.t === 'upkeep' || v.due) return { text: v.kind === 'renewal' && v.due ? v.due : when(v.due), variant: colour }
  return null
})
</script>

<template>
  <Badge v-if="badge" :variant="badge.variant">{{ badge.text }}</Badge>
</template>
