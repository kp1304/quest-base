<script setup lang="ts">
// A labelled shelf with gear standing on it. Pink or yellow dots mean a reminder is due.
import type { Row } from '@/lib/model'
import Art from '@/components/Art.vue'
import { openItem } from '@/lib/route'
import { comingText, lampOf } from '@/lib/store'

defineProps<{ title: string; items: Row[] }>()
const TEXT = { late: 'overdue', soon: 'due within 30 days', ask: 'needs a date', ok: '' }
const due = comingText
</script>

<template>
  <section
    class="rounded-xl bg-card p-3 pb-4"
    :style="{ flexGrow: items.length, flexBasis: Math.min(items.length, 3) * 7 + 'rem' }"
  >
    <h2 class="px-1 text-sm">{{ title }}</h2>
    <div
      class="grid sm:grid-cols-[repeat(auto-fit,minmax(5.8rem,1fr))] 2xl:grid-cols-[repeat(auto-fit,minmax(6.8rem,1fr))] grid-cols-[repeat(auto-fit,minmax(5.5rem,1fr))] gap-y-4"
    >
      <button
        v-for="g in items"
        :key="g.id"
        type="button"
        class="group/thing relative grid content-start justify-items-center rounded-md text-center outline-none focus-visible:ring-3 focus-visible:ring-ring"
        @click="openItem(g.id)"
      >
        <span class="grid w-full justify-items-center border-b-3 border-shelf pt-3"
          ><Art
            :name="g.kind"
            class="h-16 w-21 2xl:h-20 2xl:w-26 transition-transform group-hover/thing:-translate-y-0.5"
        /></span>
        <i
          v-if="lampOf(g.id) !== 'ok'"
          class="absolute top-1 left-[calc(50%+2.4rem)] 2xl:left-[calc(50%+2.9rem)] size-2.5 rounded-full"
          :class="
            lampOf(g.id) === 'late'
              ? 'bg-destructive'
              : lampOf(g.id) === 'soon'
                ? 'bg-[#ff4d9d]'
                : 'bg-[#ffe14d] ring-1 ring-black/40'
          "
        />
        <span class="px-1 pt-1.5 text-xs leading-tight wrap-anywhere sm:text-[13px] 2xl:text-sm"
          >{{ g.name.replace(/([a-z])\./g, '$1\u200b.')
          }}<b v-if="due(g.id)" class="block text-warning">{{ due(g.id) }}</b
          ><span v-else-if="lampOf(g.id) !== 'ok'" class="sr-only">, {{ TEXT[lampOf(g.id)] }}</span></span
        >
      </button>
    </div>
  </section>
</template>
