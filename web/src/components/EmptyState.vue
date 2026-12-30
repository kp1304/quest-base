<script setup lang="ts">
import Art from '@/components/Art.vue'
import { Empty, EmptyContent, EmptyDescription, EmptyHeader, EmptyMedia, EmptyTitle } from '@/components/ui/empty'

defineProps<{ art: string, title: string, text?: string }>()
</script>

<template>
  <Empty class="gap-4 md:p-10">
    <EmptyHeader>
      <EmptyMedia><Art :name="art" class="h-20 w-28" /></EmptyMedia>
      <EmptyTitle>{{ title }}</EmptyTitle>
      <EmptyDescription v-if="text">{{ text }}</EmptyDescription>
    </EmptyHeader>
    <EmptyContent v-if="$slots.default"><slot /></EmptyContent>
  </Empty>
</template>
