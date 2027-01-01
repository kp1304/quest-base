<script setup lang="ts">
// Everything about one person, to read, copy, call and mail.
import { ExternalLink, Mail, Phone } from '@lucide/vue'
import { computed } from 'vue'
import CopyField from '@/components/CopyField.vue'
import ContactPhoto from '@/components/contacts/ContactPhoto.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import type { Contact, WayList } from '@/lib/contacts'
import { addressText } from '@/lib/contacts'
import { cap } from '@/lib/model'

const props = defineProps<{ contact: Contact }>()
/** A web address that can be opened, or nothing. Other kinds of links are never opened. */
const site = (v: string) => (/^https?:\/\//i.test(v) ? v : /^[\w-]+(\.[\w-]+)+(\/\S*)?$/.test(v) ? 'https://' + v : '')
const WAYS: [WayList, string, any, string, (v: string) => string][] = [
  ['phones', 'Phone', Phone, 'Call', v => 'tel:' + v.replace(/[^+\d*#]/g, '')],
  ['emails', 'Mail', Mail, 'Mail', v => 'mailto:' + encodeURIComponent(v)],
  ['urls', 'Website', ExternalLink, 'Open', site],
  ['chats', 'Chat', ExternalLink, 'Open', site],
]
const rows = computed(() => {
  const c = props.contact
  const pieces = [c.prefix, c.first, c.middle, c.last, c.suffix].filter(Boolean).join(' ')
  return [
    ['Full name', pieces === c.name ? '' : pieces],
    ['Nickname', c.nick],
    ['Role', c.role],
    ['Birthday', c.bday.replace(/^--/, '')],
    ['Anniversary', c.anniversary.replace(/^--/, '')],
    ...c.addresses.map(a => [a.label ? `Address, ${a.label}` : 'Address', addressText(a)]),
    ...c.related.map(r => [r.label ? cap(r.label) : 'Related', r.v]),
    ['Gender', c.gender],
    ['Language', c.lang],
    ['Time zone', c.zone],
    ['Notes', c.note],
  ].filter(x => x[1])
})
</script>

<template>
  <div class="flex items-center gap-4">
    <ContactPhoto :name="contact.name" :photo="contact.photo" class="size-24 text-4xl" />
    <div class="min-w-0 wrap-anywhere">
      <p v-if="contact.title">{{ contact.title }}</p>
      <p v-if="contact.org || contact.dept" class="text-muted-foreground">
        {{ [contact.org, contact.dept].filter(Boolean).join(', ') }}
      </p>
      <p v-if="contact.groups.length" class="mt-1 flex flex-wrap gap-1.5">
        <Badge v-for="g in contact.groups" :key="g">{{ g }}</Badge>
      </p>
    </div>
  </div>
  <template v-for="[k, l, icon, verb, link] in WAYS" :key="k">
    <div v-if="contact[k].length" class="grid gap-3">
      <div v-for="w in contact[k]" :key="w.v" class="flex items-end gap-2">
        <CopyField class="min-w-0 flex-1" :label="w.label ? `${l}, ${w.label}` : l" :text="w.v" /><Button
          v-if="link(w.v)"
          as="a"
          :href="link(w.v)"
          :target="verb === 'Open' ? '_blank' : undefined"
          rel="noopener noreferrer"
          variant="secondary"
          size="icon"
          class="size-10 pointer-coarse:size-11"
          :aria-label="`${verb} ${w.v}`"
          ><component :is="icon"
        /></Button>
      </div>
    </div>
  </template>
  <dl v-if="rows.length" class="grid gap-3 text-sm">
    <div v-for="([l, v], i) in rows" :key="i">
      <dt class="text-muted-foreground">{{ l }}</dt>
      <dd class="text-base whitespace-pre-line wrap-anywhere">{{ v }}</dd>
    </div>
  </dl>
  <p v-if="contact.sources.length" class="flex flex-wrap items-center gap-1.5 text-sm text-muted-foreground">
    From <Badge v-for="s in contact.sources" :key="s" variant="secondary">{{ cap(s) }}</Badge>
  </p>
</template>
