<script setup lang="ts">
// Everybody from all your phones and accounts, and who is in there twice.
import { Download, Import, Pencil, Plus } from '@lucide/vue'
import { computed, onMounted, ref, watch } from 'vue'
import ContactCard from '@/components/contacts/ContactCard.vue'
import DoubleContacts from '@/components/contacts/DoubleContacts.vue'
import GoneContacts from '@/components/contacts/GoneContacts.vue'
import ContactDialog from '@/components/dialogs/ContactDialog.vue'
import GroupDialog from '@/components/dialogs/GroupDialog.vue'
import ImportDialog from '@/components/dialogs/ImportDialog.vue'
import EmptyState from '@/components/EmptyState.vue'
import FilterBar from '@/components/FilterBar.vue'
import PageHeader from '@/components/PageHeader.vue'
import { Button } from '@/components/ui/button'
import type { Contact, Contacts, Follow } from '@/lib/contacts'
import {
  addressText,
  blank,
  findGroups,
  followNextcloud,
  loadContacts,
  phoneKey,
  readPhotos,
  sendContacts,
  TEXT_KEYS,
  toCards,
  WAYS,
} from '@/lib/contacts'
import { api } from '@/lib/api'
import { download } from '@/lib/download'
import { AREAS, clock, today, uid } from '@/lib/model'
import { area, onSide } from '@/lib/route'
import { app, fail, sayUndo } from '@/lib/store'
import { confirm, openDialog, ui } from '@/lib/ui'

// Everybody, and below that the ones on the side you are on. Duplicates are only looked for on one side.
const every = ref<Contacts>()
const all = computed(
  () =>
    every.value &&
    (Object.fromEntries(Object.entries(every.value).filter(([, c]) => !c.hidden && onSide(c.area))) as Contacts),
)
const loose = computed(() => Object.entries(every.value || {}).filter(([, c]) => !c.hidden && !c.area))
const putAll = (side: string) =>
  apply(
    Object.fromEntries(loose.value.map(([i, c]) => [i, { ...c, area: side }])),
    [],
    `${loose.value.length} contacts are now under ${AREAS[side]}.`,
  )
const open = ref('')
const draft = ref<Contact>()
const search = ref('')
const filter = ref('all')
const room = ref(100)
const busy = ref(false)
const follow = ref<Follow>()
const load = async () => {
  ;[every.value, follow.value] = await Promise.all([loadContacts(), api({ op: 'contacts_follow' })])
}
onMounted(() => {
  if (app.mode === 'server') load().catch(fail)
})
watch(
  () => app.followed,
  () => {
    load().catch(fail)
  },
)
const setFollow = (on: boolean) =>
  api({ op: 'contacts_follow', on }).then(f => {
    follow.value = f
  }, fail)
const readNow = async () => {
  try {
    if (await followNextcloud(area.value)) sayUndo('Your contacts are up to date with Nextcloud.')
  } finally {
    await load()
  }
}
const sources = computed(() => [...new Set(Object.values(all.value || {}).flatMap(c => c.sources))].sort())
/** The groups you put people in, with how many are in each. The `groups` below are duplicates. */
const teams = computed(() => {
  const n = new Map<string, number>()
  for (const c of Object.values(all.value || {})) for (const g of c.groups) n.set(g, (n.get(g) || 0) + 1)
  return [...n].sort(([a], [b]) => a.localeCompare(b))
})
const teamNames = computed(() => teams.value.map(t => t[0]))
const team = computed(() => (filter.value.startsWith('g:') ? filter.value.slice(2) : ''))
/** The group that is open in its dialog. Empty is a new one. */
const openTeam = ref<string>()
const teamDone = (name: string) => {
  openTeam.value = undefined
  filter.value = name ? 'g:' + name : 'all'
}
watch(teamNames, l => {
  if (team.value && !l.includes(team.value)) filter.value = 'all'
})
const gone = computed(() => Object.entries(all.value || {}).filter(([, c]) => c.left))
const groups = computed(() => findGroups(all.value || {}))
const total = computed(() => Object.keys(all.value || {}).length)
const options = computed((): [string, string][] =>
  total.value
    ? [
        ['all', `Everybody, ${total.value}`],
        ['twice', `Duplicates, ${groups.value.length}`],
        ...(gone.value.length ? [['left', `Gone from Nextcloud, ${gone.value.length}`] as [string, string]] : []),
        ...sources.value.map((s): [string, string] => ['s:' + s, s]),
      ]
    : [],
)
watch(
  () => gone.value.length,
  n => {
    if (!n && filter.value === 'left') filter.value = 'all'
  },
)
watch([search, filter], () => {
  room.value = 100
})
const rows = computed(() => {
  const s = search.value.trim().toLowerCase()
  const number = /^[+\d][\d\s()./-]{2,}$/.test(s) ? s.replace(/\D/g, '').replace(/^(0+|62)/, '') : ''
  return Object.entries(all.value || {})
    .map(([id, c]) => ({ id, ...c }))
    .filter(
      c =>
        (!filter.value.startsWith('s:') || c.sources.includes(filter.value.slice(2))) &&
        (!team.value || c.groups.includes(team.value)) &&
        (!s ||
          (number && c.phones.some(p => (phoneKey(p.v) || p.v.replace(/\D/g, '')).includes(number))) ||
          [
            ...TEXT_KEYS.filter(k => k !== 'photo').map(k => c[k]),
            ...WAYS.flatMap(k => c[k].map(w => w.v)),
            ...c.addresses.map(addressText),
            ...c.groups,
          ]
            .join('\n')
            .toLowerCase()
            .includes(s)),
    )
    .sort((a, b) => a.name.localeCompare(b.name))
})

/* every change goes through here, so every change can be undone */
const apply = async (save: Contacts, drop: string[], message = '', canUndo = true) => {
  const was = every.value!
  const back: Contacts = {}
  const gone: string[] = []
  for (const i of [...Object.keys(save), ...drop])
    was[i] ? (back[i] = JSON.parse(JSON.stringify(was[i]))) : gone.push(i)
  busy.value = true
  try {
    await sendContacts(JSON.parse(JSON.stringify(save)), drop)
    const n = { ...was, ...save }
    drop.forEach(i => delete n[i])
    every.value = n
    if (message) sayUndo(message, canUndo ? () => apply(back, gone, 'Undone.', false) : undefined)
    return true
  } catch (x) {
    fail(x)
    return false
  } finally {
    busy.value = false
  }
}

const add = () => {
  draft.value = { ...blank(), area: area.value }
  open.value = uid()
}
const close = () => {
  open.value = ''
  draft.value = undefined
}
const show = (id: string) => {
  draft.value = undefined
  open.value = id
}
const save = async (c: Contact) => {
  if (await apply({ [open.value]: c }, [], `Saved ${c.name}.`)) {
    draft.value = undefined
    open.value = ''
  }
}
// Somebody who is still in Nextcloud is hidden instead, or the next look there would bring them back.
const remove = async () => {
  const id = open.value
  const c = all.value![id]
  const n = c.name
  if (
    await confirm({
      title: `Delete ${n}?`,
      text: `It goes from this list only, not from your phone or account${c.nc.length && !c.left ? ', and Nextcloud does not bring it back' : ''}. You can undo this right after.`,
      yes: 'Delete',
      danger: true,
    })
  ) {
    open.value = ''
    c.nc.length && !c.left
      ? apply({ [id]: { ...c, hidden: true } }, [], `Deleted ${n}.`)
      : apply({}, [id], `Deleted ${n}.`)
  }
}
const write = async () => {
  const l = /^[sg]:/.test(filter.value) ? rows.value : Object.values(all.value!)
  busy.value = true
  try {
    download(`contacts-${today()}.vcf`, toCards(l, await readPhotos(l.map(c => c.photo))), 'text/vcard')
  } catch (x) {
    fail(x)
  } finally {
    busy.value = false
  }
}
</script>

<template>
  <div class="grid gap-5">
    <PageHeader title="Contacts">
      <template v-if="all">
        <Button v-if="total" variant="secondary" :disabled="busy" @click="write"><Download />Export</Button>
        <Button variant="secondary" @click="openDialog('import')"><Import />Import</Button>
        <Button @click="add"><Plus />Add contact</Button>
      </template>
    </PageHeader>
    <EmptyState
      v-if="app.mode !== 'server'"
      art="phone"
      title="This page needs your own server"
      text="Your contacts are kept there, and nowhere else."
    />
    <p v-else-if="!all" class="text-muted-foreground" role="status">Opening your contacts</p>
    <p v-if="all && follow?.can && follow.on" class="text-sm text-muted-foreground" role="status">
      {{ follow.trouble ? `Nextcloud could not be read: ${follow.trouble}. ` : ''
      }}{{
        follow.at
          ? `Last read from Nextcloud: ${clock(follow.at)}.`
          : follow.trouble
            ? ''
            : 'Nextcloud has not been read yet.'
      }}
    </p>
    <EmptyState
      v-if="all && !total"
      art="phone"
      title="All your contacts in one place"
      text="Bring in the list from each phone and each mail account, or connect Nextcloud under Files and they come in every day. Then see who is in there twice, and merge them."
      ><Button @click="openDialog('import')"><Import />Import contacts</Button></EmptyState
    >
    <template v-if="all && total">
      <FilterBar v-model:filter="filter" v-model:search="search" :options="options" />
      <div class="flex flex-wrap items-center gap-2" role="group" aria-label="Groups">
        <Button
          v-for="[g, n] in teams"
          :key="g"
          size="sm"
          :variant="team === g ? 'default' : 'outline'"
          :aria-pressed="team === g"
          @click="filter = team === g ? 'all' : 'g:' + g"
          >{{ g }}, {{ n }}</Button
        >
        <Button v-if="team" size="sm" variant="secondary" @click="openTeam = team"><Pencil />Change group</Button>
        <Button v-else size="sm" variant="secondary" @click="openTeam = ''"><Plus />New group</Button>
      </div>
      <div v-if="loose.length" class="flex flex-wrap items-center gap-3 rounded-lg border bg-card p-4">
        <p class="min-w-0 flex-1 basis-60">
          {{ loose.length }} {{ loose.length > 1 ? 'contacts are' : 'contact is' }} not sorted yet, so only in Personal.
        </p>
        <div class="flex flex-wrap gap-2">
          <Button
            v-for="(l, k) in AREAS"
            :key="k"
            size="sm"
            variant="secondary"
            :disabled="busy"
            @click="putAll(String(k))"
            >All {{ l.toLowerCase() }}</Button
          >
        </div>
      </div>

      <div
        v-if="gone.length && filter !== 'left'"
        class="flex flex-wrap items-center gap-3 rounded-lg border bg-card p-4"
      >
        <p class="min-w-0 flex-1 basis-60">
          {{ gone.length }} {{ gone.length > 1 ? 'contacts are' : 'contact is' }} no longer in Nextcloud.
        </p>
        <Button size="sm" variant="secondary" @click="filter = 'left'"
          >Look at {{ gone.length > 1 ? 'them' : 'it' }}</Button
        >
      </div>

      <GoneContacts v-if="filter === 'left'" :gone="gone" :busy="busy" :apply="apply" />
      <!-- KeepAlive: what you unticked is still so when you come back from another list -->
      <KeepAlive
        ><DoubleContacts v-if="filter === 'twice'" :all="all" :groups="groups" :busy="busy" :apply="apply"
      /></KeepAlive>
      <template v-if="filter !== 'left' && filter !== 'twice'">
        <div v-if="rows.length" class="fluid-grid gap-3 [--min:21rem]">
          <ContactCard v-for="c in rows.slice(0, room)" :key="c.id" :contact="c" @open="show(c.id)" />
        </div>
        <EmptyState v-else art="phone" title="Nobody matches" text="Try another search." />
        <Button v-if="rows.length > room" variant="secondary" class="mx-auto" @click="room += 300"
          >Show more of {{ rows.length }}</Button
        >
      </template>
    </template>

    <ContactDialog
      v-if="open && all && (draft || all[open])"
      :key="open"
      :contact="draft || all[open]"
      :groups="teamNames"
      :is-new="!!draft"
      :busy="busy"
      @close="close"
      @save="save"
      @remove="remove"
    />
    <GroupDialog
      v-if="openTeam !== undefined && all"
      :group="openTeam"
      :groups="teamNames"
      :all="all"
      :busy="busy"
      :apply="apply"
      @close="openTeam = undefined"
      @done="teamDone"
    />
    <ImportDialog
      v-if="ui.dialog === 'import' && all"
      :contacts="all"
      :follow="follow"
      :read-now="readNow"
      :save="apply"
      @follow="setFollow"
      @done="filter = groups.length ? 'twice' : 'all'"
    />
  </div>
</template>
