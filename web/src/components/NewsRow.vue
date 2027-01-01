<script setup lang="ts">
import { Bookmark, BookmarkX, Circle, CircleCheck, Flag, ShieldAlert } from '@lucide/vue'
import { computed } from 'vue'
import NewsPicture from '@/components/news/NewsPicture.vue'
import RowMenu from '@/components/RowMenu.vue'
import { Badge } from '@/components/ui/badge'
import { dayOf } from '@/lib/model'
import type { News } from '@/lib/news'
import { touches } from '@/lib/news'
import { goTo, newItem } from '@/lib/route'

const props = defineProps<{ item: News; site: string; small?: boolean }>()
const emit = defineEmits<{ read: [boolean]; keep: [boolean] }>()
const about = computed(() => touches(props.item))
const ago = computed(() => {
  const m = Math.max(0, Math.round((Date.now() / 1000 - props.item.at) / 60))
  return m < 60 ? `${m} min ago` : m < 1440 ? `${Math.round(m / 60)} h ago` : dayOf(props.item.at)
})
const quest = () => {
  emit('read', true)
  goTo('quests')
  newItem('quest', { name: props.item.title.slice(0, 120), line: 'side', note: props.item.link })
}
</script>

<template>
  <div class="relative flex items-start gap-2 rounded-md border border-transparent px-2 py-3 hover:bg-accent/50">
    <NewsPicture v-if="!small && item.pic" :id="item.id" class="mr-1" />
    <div class="grid min-w-0 flex-1 gap-1">
      <a
        :href="item.link"
        target="_blank"
        rel="noopener noreferrer"
        class="w-fit max-w-prose rounded-sm wrap-anywhere outline-none after:absolute after:inset-0 hover:underline focus-visible:ring-3 focus-visible:ring-ring"
        :class="item.read ? 'text-muted-foreground' : 'font-bold'"
        @click="emit('read', true)"
        @auxclick="emit('read', true)"
        >{{ item.title }}</a
      >
      <p
        v-if="!small && (item.about || item.text)"
        class="line-clamp-2 max-w-prose text-sm wrap-anywhere text-muted-foreground"
      >
        {{ item.about || item.text }}
      </p>
      <p class="flex flex-wrap items-center gap-x-3 gap-y-1 text-sm text-muted-foreground">
        <Badge v-if="about.name" :variant="about.danger ? 'warning' : 'secondary'"
          ><ShieldAlert v-if="about.danger" />{{
            about.danger ? `Warning about ${about.name}` : `You use ${about.name}`
          }}</Badge
        >
        <Badge v-if="item.score === 2 && !small" variant="success">Your interest</Badge>
        <span>{{ site }}, {{ ago }}</span
        ><span v-if="item.kept" class="flex items-center gap-1"><Bookmark class="size-4" />Kept</span>
      </p>
    </div>
    <RowMenu
      v-if="!small"
      :label="`More for ${item.title}`"
      :choices="[
        {
          name: item.kept ? 'No longer keep' : 'Keep',
          icon: item.kept ? BookmarkX : Bookmark,
          run: () => emit('keep', !item.kept),
        },
        { name: 'Make it a quest', icon: Flag, run: quest },
        {
          name: item.read ? 'Mark as unread' : 'Mark as read',
          icon: item.read ? Circle : CircleCheck,
          run: () => emit('read', !item.read),
        },
      ]"
    />
  </div>
</template>
