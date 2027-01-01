<script setup lang="ts">
// A computer that needs something: important updates, a restart, or room on its disk.
import { computed } from 'vue'
import Art from '@/components/Art.vue'
import { Badge } from '@/components/ui/badge'
import { Item, ItemActions, ItemContent, ItemDescription, ItemMedia, ItemTitle } from '@/components/ui/item'
import type { Row } from '@/lib/model'
import { AREAS, cap } from '@/lib/model'
import { openItem } from '@/lib/route'
import { needs } from '@/lib/servers'
import { isHere, sideOf } from '@/lib/store'

const props = defineProps<{ item: Row; picture?: boolean; showSide?: boolean; all?: boolean }>()
const what = computed(() => needs(props.item, props.all))
</script>

<template>
  <Item size="sm" class="relative flex-nowrap px-2 py-1.5 hover:bg-accent/40">
    <ItemMedia v-if="picture" class="w-11 justify-center"><Art :name="item.kind" class="h-9 w-11" /></ItemMedia>
    <ItemContent class="min-w-0 gap-0 py-1">
      <ItemTitle class="text-base font-normal"
        ><button
          type="button"
          class="text-left outline-none wrap-anywhere after:absolute after:inset-0 after:rounded-md focus-visible:after:ring-3 focus-visible:after:ring-ring/50"
          @click="openItem(item.id)"
        >
          {{ item.name }}
        </button></ItemTitle
      >
      <ItemDescription class="line-clamp-none text-wrap">{{ cap(what.join(', ')) }}</ItemDescription>
    </ItemContent>
    <Badge v-if="showSide && !isHere(item)" variant="outline">{{ AREAS[sideOf(item) || 'personal'] }}</Badge>
    <ItemActions v-if="$slots.default" class="relative z-1"><slot /></ItemActions>
  </Item>
</template>
