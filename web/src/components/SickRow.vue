<script setup lang="ts">
// A disk that says itself that it is failing or worn.
import { TriangleAlert } from '@lucide/vue'
import { Button } from '@/components/ui/button'
import { Item, ItemActions, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import { goTo } from '@/lib/route'

defineProps<{ drive: { name: string; state: string } }>()
</script>

<template>
  <Item size="sm" class="px-2 py-1.5">
    <ItemContent class="min-w-48 gap-0 py-1">
      <ItemTitle class="text-base font-normal"
        ><TriangleAlert
          class="size-5 shrink-0"
          :class="drive.state === 'bad' ? 'text-destructive' : 'text-warning'"
        />{{ drive.state === 'bad' ? `${drive.name} is failing` : `Keep an eye on ${drive.name}` }}</ItemTitle
      >
      <ItemDescription class="line-clamp-none">{{
        drive.state === 'bad'
          ? 'The disk itself says so. Copy what matters off it now, and replace it.'
          : 'The disk reports wear, damage or heat. Make sure what is on it has another copy.'
      }}</ItemDescription>
    </ItemContent>
    <ItemActions><Button size="sm" variant="secondary" @click="goTo('drives')">Open Drives</Button></ItemActions>
  </Item>
</template>
