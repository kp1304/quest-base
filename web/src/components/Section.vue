<script setup lang="ts">
// A titled card. Every block of content on every page sits in one.
import { Card, CardAction, CardContent, CardDescription, CardHeader, CardTitle } from '@/components/ui/card'

defineProps<{ title: string, description?: string }>()
</script>

<template>
  <Card class="gap-3 py-5">
    <CardHeader class="px-5">
      <CardTitle class="text-lg">{{ title }}</CardTitle>
      <CardDescription v-if="description">{{ description }}</CardDescription>
      <CardAction v-if="$slots.action" class="-my-1.5"><slot name="action" /></CardAction>
    </CardHeader>
    <CardContent class="px-3"><slot /></CardContent>
  </Card>
</template>
