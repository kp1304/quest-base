<script setup lang="ts">
// The round-up by your own AI, by subject. The sentences are from the AI, the titles and links from the sites.
import { Sparkles } from '@lucide/vue'
import { computed } from 'vue'
import NewsPicture from '@/components/news/NewsPicture.vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import type { NewsState, Source, Story } from '@/lib/news'
import { topicName } from '@/lib/news'

const props = defineProps<{ state: NewsState }>()
const emit = defineEmits<{ make: []; read: [Source]; setup: [] }>()
const round = computed(() => props.state.round)
const ready = computed(() => !!props.state.ai && !!props.state.words.length)
const busy = computed(() => ['sort', 'write'].includes(round.value.step))
const groups = computed(() => {
  const g: Record<string, Story[]> = {}
  round.value.stories.forEach(s => (g[s.topic] ||= []).push(s))
  return Object.entries(g)
})
const sources = (s: Story) => s.items.slice(1)
const when = computed(() => {
  const d = new Date(round.value.at * 1000)
  const p = (n: number) => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${p(d.getMonth() + 1)}-${p(d.getDate())} at ${p(d.getHours())}:${p(d.getMinutes())}`
})
const count = computed(() => {
  const n = round.value.stories.length
  return n === 1 ? '1 story' : `${n} stories`
})
/** One line about the next one, or nothing. */
const status = computed(() => {
  const r = round.value
  const host = props.state.ai?.host
  if (!ready.value || !props.state.on) return ''
  if (r.step === 'failed') return `The last try did not work: the answers of ${props.state.ai?.model} were not usable.`
  if (!busy.value) return ''
  if (r.wait === 'away') return `It is made once ${host} is on.`
  if (r.wait === 'game') return `It is made when you stop playing on ${host}.`
  if (r.wait === 'hot') return `It is made when ${host} has cooled down.`
  if (!r.asked) return `It goes on when nobody uses ${host}.`
  return r.step === 'sort'
    ? 'Your AI puts the stories together. This can take a few minutes.'
    : 'Your AI writes it now.'
})
</script>

<template>
  <Section
    title="Round-up"
    fold="news-round"
    :summary="round.at ? count : ''"
    :description="round.at ? `Written by your AI on ${when}, so check the source before you rely on it.` : undefined"
  >
    <template #action
      ><Button v-if="ready" variant="secondary" size="sm" :disabled="busy && round.asked" @click="emit('make')"
        ><Sparkles />Make one now</Button
      ><Button v-else variant="secondary" size="sm" @click="emit('setup')"><Sparkles />Set it up</Button></template
    >
    <div class="grid gap-4 px-2">
      <p v-if="status" role="status" class="text-muted-foreground">{{ status }}</p>
      <p v-if="!ready">Write what you like and choose your AI, and it sums up the news for you once a day.</p>
      <p v-else-if="!round.at && !status" class="text-muted-foreground">
        Your AI makes one every day while nobody uses {{ state.ai?.host }}.
      </p>
      <p v-else-if="round.at && !groups.length" class="text-muted-foreground">
        There was nothing new about what you like.
      </p>
      <div v-for="[topic, stories] in groups" :key="topic" class="grid gap-2">
        <h3 class="font-bold text-primary">{{ topicName(topic) }}</h3>
        <ul class="grid gap-3">
          <li v-for="s in stories" :key="s.items[0].id" class="flex items-start gap-3">
            <NewsPicture v-if="s.items[0].pic" :id="s.items[0].id" />
            <div class="grid max-w-prose min-w-0 flex-1 gap-1 wrap-anywhere">
              <a
                :href="s.items[0].link"
                target="_blank"
                rel="noopener noreferrer"
                class="w-fit rounded-sm outline-none hover:underline focus-visible:ring-3 focus-visible:ring-ring"
                :class="s.items[0].read ? 'text-muted-foreground' : 'font-bold'"
                @click="emit('read', s.items[0])"
                @auxclick="emit('read', s.items[0])"
                >{{ s.items[0].title }}</a
              >
              <p v-if="s.text">{{ s.text }}</p>
              <p class="flex flex-wrap gap-x-3 text-sm text-muted-foreground">
                <span>{{ s.items[0].site }}</span><span v-if="sources(s).length"
                  >Also:
                  <template v-for="(i, n) in sources(s)" :key="i.id"
                    ><template v-if="n">, </template
                    ><a
                      :href="i.link"
                      :title="i.title"
                      target="_blank"
                      rel="noopener noreferrer"
                      class="underline"
                      @click="emit('read', i)"
                      @auxclick="emit('read', i)"
                      >{{ i.site }}</a
                    ></template
                  ></span
                >
              </p>
            </div>
          </li>
        </ul>
      </div>
    </div>
  </Section>
</template>
