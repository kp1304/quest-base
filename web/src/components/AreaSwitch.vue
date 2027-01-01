<script setup lang="ts">
// Personal or work. One switch for the whole app: in the side bar, and above the lists on a phone.
import { Briefcase, House } from '@lucide/vue'
import { lateElsewhere } from '@/lib/store'
import { area, goSide } from '@/lib/route'

defineProps<{ small?: boolean }>()
const SIDES = [
  { id: 'personal', name: 'Personal', icon: House },
  { id: 'work', name: 'Work', icon: Briefcase },
]
</script>

<template>
  <div
    role="group"
    aria-label="Personal or work"
    class="flex gap-1 rounded-lg bg-black/25 p-1 text-sidebar-foreground max-md:bg-sidebar"
    :class="small && 'flex-col'"
  >
    <button
      v-for="s in SIDES"
      :key="s.id"
      type="button"
      :aria-pressed="area === s.id"
      :title="small ? s.name : undefined"
      class="relative flex min-h-10 flex-1 items-center justify-center gap-2 rounded-md outline-none hover:bg-sidebar-accent focus-visible:ring-3 focus-visible:ring-ring aria-pressed:bg-sidebar-accent aria-pressed:font-bold"
      @click="goSide(s.id)"
    >
      <component :is="s.icon" class="size-5 shrink-0" /><span :class="small && 'sr-only'">{{ s.name }}</span>
      <i
        v-if="area !== s.id && lateElsewhere"
        class="absolute top-1.5 right-1.5 size-2.5 rounded-full bg-primary"
        :title="`${lateElsewhere} late`"
        ><span class="sr-only">, {{ lateElsewhere }} late</span></i
      >
    </button>
  </div>
</template>
