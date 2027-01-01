<script setup lang="ts">
// The news about one subject. Press the title to fold it; that is kept on this device.
import { ChevronDown } from '@lucide/vue'
import { computed, ref } from 'vue'
import NewsRow from '@/components/NewsRow.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import type { News } from '@/lib/news'
import { rows } from '@/lib/news'

const props = defineProps<{
  topic: string
  title: string
  items: News[]
  names: Record<number, string>
  /** Leave nothing out of a site that writes a lot. */
  flat: boolean
  limit: number
}>()
const emit = defineEmits<{ read: [News, boolean]; keep: [News, boolean] }>()
const more = ref(0)
/** The days of which you opened everything from a site. */
const opened = ref(new Set<string>())
const lines = computed(() => (props.flat ? props.items.map(item => ({ item })) : rows(props.items, opened.value)))
const shown = computed(() => props.limit + more.value)
const unread = computed(() => props.items.filter(n => !n.read).length)
</script>

<template>
  <Section :title="title" :fold="`news-topic-${topic}`" :summary="`${items.length} items, ${unread} unread`">
    <div class="divided">
      <template v-for="r in lines.slice(0, shown)" :key="'item' in r ? r.item.id : r.key">
        <NewsRow
          v-if="'item' in r"
          :item="r.item"
          :site="names[r.item.feed]"
          @read="emit('read', r.item, $event)"
          @keep="emit('keep', r.item, $event)"
        />
        <div v-else class="py-1">
          <Button variant="ghost" size="sm" @click="opened.add(r.key)"
            ><ChevronDown />{{ r.more }} more from {{ names[r.feed] }}</Button
          >
        </div>
      </template>
    </div>
    <Button v-if="lines.length > shown" variant="ghost" class="mt-2" @click="more += 20">Show more</Button>
  </Section>
</template>
