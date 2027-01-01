<script setup lang="ts">
// What the map says about one dot: who gets in there, and where it gets in itself.
import { Plus, SquareArrowOutUpRight } from '@lucide/vue'
import { computed } from 'vue'
import { Button } from '@/components/ui/button'
import { cap } from '@/lib/model'
import { newItem, openItem } from '@/lib/route'
import type { Dot, Line, SshMap } from '@/lib/sshmap'
import { app } from '@/lib/store'

const props = defineProps<{ dot: Dot; map: SshMap }>()
const emit = defineEmits<{ choose: [string] }>()
const gear = computed(() => (props.dot.type === 'gear' ? app.items[props.dot.id] : undefined))
const nameOf = (id: string) => props.map.dots.find(d => d.id === id)?.name || ''
const about = computed(() => {
  const d = props.dot
  if (d.type === 'key') return 'A key that may log in, but is not under SSH keys here'
  if (d.kind === 'hidden') return 'Outside your home'
  const kind = d.type === 'gear' ? cap(d.kind) : 'Not in your gear'
  return [kind, gear.value?.where, d.away && 'outside your home'].filter(Boolean).join(', ')
})
/** One arrow in words. */
const say = (l: Line) => {
  const as = l.users.length ? ` as ${l.users.join(' or ')}` : ''
  const went =
    l.been && l.set
      ? 'has connected before and is set up to go'
      : l.been
        ? 'has connected before'
        : 'is set up to go there'
  const there = l.been || l.set ? `. It ${went}` : ''
  if (l.how === 'key')
    return `May log in${as} with ${l.keys.join(' and ')}${l.limited ? ', for certain things only' : ''}${there}`
  if (l.how === 'ticked') {
    const host = app.items[l.to]
    return host?.sshSeen && !host.sshSeen.closed
      ? `Ticked under Connect devices, but its key was not there at the last scan${there}`
      : `Ticked under Connect devices. Not checked there${there}`
  }
  return `${cap(went)}${as}. ${
    app.items[l.to]?.sshSeen && !app.items[l.to].sshSeen.closed
      ? 'No key of it is in the list there'
      : 'Whether a key opens it is not known'
  }`
}
const groups = computed(() => [
  {
    title: 'Logs in to',
    rows: props.map.lines.filter(l => l.from === props.dot.id).map(l => ({ l, id: l.to })),
  },
  {
    title: 'Lets in',
    rows: props.map.lines.filter(l => l.to === props.dot.id).map(l => ({ l, id: l.from })),
  },
])
const add = () => {
  const user = props.map.lines.find(l => l.to === props.dot.id && l.users.length)?.users[0]
  // A name on its own says nothing about the user, so the address is only filled in when that is known.
  const host = [props.dot.name, ...props.dot.names].find(n => n.includes('.')) || props.dot.name
  newItem('asset', { kind: 'server', name: props.dot.name, ...(user && { ssh: `${user}@${host}` }) })
}
</script>

<template>
  <div class="grid content-start gap-4" aria-live="polite">
    <div class="grid gap-0.5">
      <h3 class="text-lg font-bold wrap-anywhere">{{ dot.name }}</h3>
      <p class="text-sm text-muted-foreground">{{ about }}</p>
      <p v-if="dot.names.length && dot.kind !== 'hidden'" class="text-sm wrap-anywhere text-muted-foreground">
        {{ dot.names.join(', ') }}
      </p>
    </div>
    <p v-if="dot.kind === 'hidden'" class="text-sm">
      {{ nameOf(map.lines.find(l => l.to === dot.id)?.from || '') }} keeps the names of servers scrambled.
      {{ dot.names[0] }} of them {{ dot.names[0] === '1' ? 'is' : 'are' }} none of your home addresses, so nobody can
      tell where {{ dot.names[0] === '1' ? 'it is' : 'they are' }}. One server can count up to three times. Give a
      server a name in ~/.ssh/config there, and it gets its own dot.
    </p>
    <p v-if="dot.type === 'key'" class="text-sm">
      Do you know it? Add it under SSH keys and link it to its device. If not, take its line out of
      ~/.ssh/authorized_keys.
    </p>
    <p v-if="gear?.sshSeen?.closed" class="text-sm">
      Windows keeps its list for administrators closed to the helper, so not everybody who may log in is shown.
    </p>
    <template v-for="g in groups" :key="g.title">
      <section v-if="g.rows.length" class="grid gap-2">
        <h4 class="font-bold">{{ g.title }}</h4>
        <ul class="grid gap-2">
          <li v-for="r in g.rows" :key="r.id" class="text-sm">
            <button
              type="button"
              class="rounded-sm text-left text-base underline underline-offset-4 outline-none wrap-anywhere focus-visible:ring-3 focus-visible:ring-ring"
              @click="emit('choose', r.id)"
            >
              {{ nameOf(r.id) }}</button><span class="block wrap-anywhere text-muted-foreground">{{ say(r.l) }}.</span>
          </li>
        </ul>
      </section>
    </template>
    <p v-if="!groups.some(g => g.rows.length)" class="text-sm">No connections are known.</p>
    <Button v-if="gear" variant="secondary" class="w-fit" @click="openItem(dot.id)"
      ><SquareArrowOutUpRight />Open</Button
    >
    <Button v-else-if="dot.type === 'server' && dot.kind !== 'hidden'" variant="secondary" class="w-fit" @click="add"
      ><Plus />Add to Gear</Button
    >
  </div>
</template>
