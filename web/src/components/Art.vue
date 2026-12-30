<script setup lang="ts">
// Any picture in the app, by name. It follows the theme.
import { computed } from 'vue'
import { drawing } from '@/lib/art'
import { skin } from '@/lib/ui'

const props = withDefaults(defineProps<{ name: string, count?: number, level?: number }>(), { count: 1, level: 100 })
const art = computed(() => drawing(props.name, skin.value === 'neon', props.count, props.level))
</script>

<template>
  <!-- eslint-disable-next-line vue/no-v-html : drawn by lib/art.js from fixed names and numbers, never from what people type -->
  <svg :class="skin === 'neon' ? 'neon-art' : ''" :viewBox="`0 0 ${art.w} ${art.h}`" :shape-rendering="skin === 'neon' ? undefined : 'crispEdges'" aria-hidden="true" v-html="art.html" />
</template>
