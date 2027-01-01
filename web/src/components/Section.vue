<script setup lang="ts">
// A titled card. Every block of content on every page sits in one. With `fold` it can be folded by its
// title, and then only says its `summary`.
import FoldButton from '@/components/FoldButton.vue'
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'
import { isFolded } from '@/lib/folds'

defineProps<{ title: string; description?: string; fold?: string; summary?: string }>()
</script>

<template>
  <Card class="gap-3 py-5">
    <CardHeader class="px-5">
      <CardTitle class="text-lg"
        ><FoldButton v-if="fold" :id="fold" class="-my-1">{{ title }}</FoldButton
        ><template v-else>{{ title }}</template></CardTitle
      >
      <CardDescription v-if="isFolded(fold) && summary">{{ summary }}</CardDescription>
      <CardDescription v-if="description">{{ description }}</CardDescription>
      <CardAction v-if="$slots.action" class="-my-1.5"><slot name="action" /></CardAction>
    </CardHeader>
    <CardContent v-if="!isFolded(fold)" class="px-3"><slot /></CardContent>
  </Card>
</template>
