<script setup lang="ts">
// Somebody's face in a circle, or the first letter of the name.
import { ref, watch } from 'vue'
import { photoUrl } from '@/lib/contacts'
import { cn } from '@/lib/utils'

const props = defineProps<{ name: string; photo: string; class?: string }>()
const broken = ref(false)
watch(
  () => props.photo,
  () => {
    broken.value = false
  },
)
const first = (n: string) => ([...n.replace(/[^\p{L}\p{N}]/gu, '')][0] || '?').toUpperCase()
</script>

<template>
  <span
    :class="
      cn(
        'grid size-11 shrink-0 place-items-center overflow-hidden rounded-full bg-secondary text-lg font-bold text-secondary-foreground',
        props.class,
      )
    "
    ><img
      v-if="photo && !broken"
      :src="photoUrl(photo)"
      :alt="`Photo of ${name}`"
      loading="lazy"
      class="size-full object-cover"
      @error="broken = true"
    /><span v-else aria-hidden="true">{{ first(name) }}</span></span
  >
</template>
