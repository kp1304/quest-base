<script setup lang="ts">
// What your own AI may and may not do, what it did, and the switch that stops it.
import { Check, Power, ShieldAlert, X } from '@lucide/vue'
import { computed, onMounted, ref } from 'vue'
import CopyField from '@/components/CopyField.vue'
import Section from '@/components/Section.vue'
import type { Worker } from '@/components/ModelSelect.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { api } from '@/lib/api'
import { clock } from '@/lib/model'
import { app, fail, gear, say } from '@/lib/store'

interface Note {
  id: number
  at: number
  host: string
  model: string
  kind: string
  seconds: number
  result: string
}
interface State {
  on: boolean
  sort: Worker | null
  news: Worker | null
  computers: { host: string; off: number; open: number; heat: number; hold: string; move: string; version: number }[]
  log: Note[]
  today: { host: string; tasks: number; seconds: number }[]
}
const state = ref<State>()
const all = ref(false)
onMounted(() =>
  api({ op: 'ai' }).then(s => {
    state.value = s
  }, fail),
)
const flip = () =>
  api({ op: 'ai_off', off: state.value!.on }).then(s => {
    state.value = s
    say(s.on ? 'Your AI may work again.' : 'Your AI is switched off, and its tasks are gone.')
  }, fail)
const MAY = [
  'Chat with you on the Chat page',
  'Turn what you type into entries, which you check before they are saved',
  'Say what window names were about, if you turned that on',
  'Sum up and round up news, and pick items and sites that fit you, if you turned that on',
]
const NEVER = [
  'Run a program or command, on this server or on a computer',
  'Go on the internet, open a link or read your files',
  'Save, change or delete anything by itself',
  'Use a model that runs at another company',
  'Run while you play a game. It stops at once, and goes on afterwards',
  'Go on when the computer gets too hot, at 85 degrees',
  'Work in the background for more than 20 minutes an hour, on battery, or while you are at that computer',
]
const KINDS: Record<string, string> = {
  ask: 'Something you typed',
  sort: 'Window names',
  news: 'News',
  sites: 'News sites',
  words: 'Search words for news sites',
  round_sort: 'News round-up, putting stories together',
  round_write: 'News round-up, writing',
}
const time = (s: number) => (s < 90 ? `${s} s` : `${Math.round(s / 60)} min`)
const windows = (host: string) => /windows/i.test(gear.value.find(g => g.host === host)?.spec?.os || '')
const helper = (host: string, win: string, unix: string) =>
  win && (windows(host) || !unix)
    ? `powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\\QuestHelper\\quest-helper.ps1" ${win}`
    : `bash ~/.local/share/quest-helper/quest-helper.sh ${unix}`
const command = (host: string, on: boolean) => {
  const w = on ? 'on' : 'off'
  return helper(host, `ai-${w}`, `ai ${w}`)
}
const now = (c: { hold: string; heat: number; version: number }) =>
  [
    c.hold === 'game' ? 'You are playing there, so it waits' : c.hold === 'hot' ? 'It is cooling down' : '',
    c.heat ? `${c.heat} °C` : c.version >= 16 ? 'does not say how warm it is, so watch that yourself' : '',
  ]
    .filter(Boolean)
    .join(', ')
const shownLog = computed(() => state.value?.log.slice(0, all.value ? 30 : 5) || [])
</script>

<template>
  <Section
    v-if="state && app.mode === 'server'"
    title="Your AI"
    description="It only gets text, and only gives text back. Both this server and the computer it runs on check that."
  >
    <template #action
      ><Badge :variant="state.on ? 'success' : 'secondary'">{{ state.on ? 'On' : 'Off' }}</Badge></template
    >
    <div class="grid gap-5 px-2">
      <div
        v-for="c in state.computers.filter(x => x.open)"
        :key="c.host"
        class="flex gap-3 rounded-lg border-2 border-warning p-3"
      >
        <ShieldAlert class="mt-0.5 size-5 shrink-0" />
        <p>
          Other devices can reach Ollama on {{ c.host }}. Anyone on that network can use it or remove its models. To
          close it, remove <code>OLLAMA_HOST</code> from its settings there and start Ollama again.
        </p>
      </div>
      <div
        v-for="c in state.computers.filter(x => x.move)"
        :key="`m${c.host}`"
        class="grid gap-3 rounded-lg border-2 border-border p-3"
      >
        <p>The AI models on {{ c.host }} are on the Windows drive. {{ c.move }} has room for them.</p>
        <CopyField
          :label="`To move them, paste this on ${c.host}`"
          :text="helper(c.host, `ai-move ${c.move}\\Ollama`, '')"
        />
      </div>
      <div class="grid gap-x-8 gap-y-4 sm:grid-cols-2">
        <div>
          <h3 class="mb-2 font-bold">It may</h3>
          <ul class="grid gap-2 text-sm">
            <li v-for="t in MAY" :key="t" class="flex gap-2"><Check class="mt-0.5 size-4 shrink-0" />{{ t }}</li>
          </ul>
        </div>
        <div>
          <h3 class="mb-2 font-bold">It can never</h3>
          <ul class="grid gap-2 text-sm">
            <li v-for="t in NEVER" :key="t" class="flex gap-2"><X class="mt-0.5 size-4 shrink-0" />{{ t }}</li>
          </ul>
        </div>
      </div>
      <p class="text-sm text-muted-foreground">
        Private keys, and passwords or tokens that look like one, are taken out before it reads anything. That is a
        safety net, so still never type one.
      </p>
      <Button :variant="state.on ? 'destructive' : 'default'" class="w-fit" @click="flip"
        ><Power />{{ state.on ? 'Switch off all AI' : 'Switch AI on' }}</Button
      >
      <div v-if="state.computers.length" class="grid gap-3">
        <div v-for="c in state.computers" :key="c.host" class="grid gap-1">
          <p v-if="now(c)" class="text-sm">
            <b>{{ c.host }}</b>: {{ now(c) }}.
          </p>
          <CopyField
            :key="`${c.host}${c.off}`"
            :label="
              c.off
                ? `Off on ${c.host} itself. To allow it again, paste this there`
                : `To block it on ${c.host} itself, paste this there`
            "
            :text="command(c.host, !!c.off)"
          />
        </div>
      </div>
      <div>
        <h3 class="font-bold">What it did</h3>
        <p v-if="state.today.length" class="text-sm text-muted-foreground">
          Last 24 hours:
          {{
            state.today
              .map(t => `${t.tasks} ${t.tasks === 1 ? 'task' : 'tasks'} on ${t.host}, ${time(t.seconds)}`)
              .join('; ')
          }}.
        </p>
        <ul v-if="state.log.length" class="mt-2 grid gap-1.5 text-sm">
          <li v-for="n in shownLog" :key="n.id" class="flex flex-wrap gap-x-3">
            <span class="text-muted-foreground tabular-nums">{{ clock(n.at) }}</span><span class="wrap-anywhere"
              >{{ KINDS[n.kind] || n.kind }} on {{ n.host }}, {{ time(n.seconds)
              }}<template v-if="n.result">. {{ n.result }}</template></span
            >
          </li>
        </ul>
        <p v-else class="text-sm text-muted-foreground">Nothing yet.</p>
        <Button v-if="state.log.length > 5" size="sm" variant="ghost" class="mt-2" @click="all = !all">{{
          all ? 'Show less' : 'Show more'
        }}</Button>
      </div>
    </div>
  </Section>
</template>
