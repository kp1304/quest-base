<script setup lang="ts">
import type { Row } from '@/lib/model'
import { computed } from 'vue'
import Art from '@/components/Art.vue'
import { Badge } from '@/components/ui/badge'
import { Card, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'
import { summary } from '@/lib/hardware'
import { cap } from '@/lib/model'
import { openItem } from '@/lib/route'
import { lampOf } from '@/lib/store'

const props = defineProps<{ item: Row }>()
const lamp = computed(() => lampOf(props.item.id))
const lines = computed(() => summary(props.item))
</script>

<template>
  <Card class="relative gap-3 overflow-hidden pt-0 pb-4 transition-colors hover:bg-accent/60">
    <div class="grid h-28 place-items-center border-b-2 border-shelf bg-spot pt-4">
      <Art :name="item.kind" class="h-full w-32 self-end" />
    </div>
    <CardHeader class="gap-1 px-3 sm:px-4">
      <CardTitle class="text-base">
        <button
          type="button"
          class="text-left outline-none wrap-anywhere after:absolute after:inset-0 after:rounded-xl focus-visible:after:ring-3 focus-visible:after:ring-ring focus-visible:after:ring-inset"
          @click="openItem(item.id)"
        >
          {{ item.name }}
        </button>
      </CardTitle>
      <CardDescription>{{
        [item.kind === 'license' ? 'Licence' : cap(item.kind), item.where].filter(Boolean).join(', ')
      }}</CardDescription>
    </CardHeader>
    <CardContent v-if="lines.length || lamp !== 'ok'" class="grid gap-1 px-3 text-sm sm:px-4">
      <span v-for="l in lines" :key="l" class="truncate">{{ l }}</span>
      <Badge v-if="lamp !== 'ok'" :variant="lamp === 'late' ? 'destructive' : 'warning'" class="mt-1">{{
        { late: 'Overdue', soon: 'Due within 30 days', ask: 'Needs a date' }[lamp]
      }}</Badge>
    </CardContent>
  </Card>
</template>
