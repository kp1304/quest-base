<script setup lang="ts">
// Everybody from all your phones and accounts, and who is in there twice.
import { Download, GitMerge, Import, Mail, Phone, Plus } from '@lucide/vue'
import { computed, onMounted, ref, watch } from 'vue'
import ContactDialog from '@/components/dialogs/ContactDialog.vue'
import ImportDialog from '@/components/dialogs/ImportDialog.vue'
import EmptyState from '@/components/EmptyState.vue'
import FilterBar from '@/components/FilterBar.vue'
import PageHeader from '@/components/PageHeader.vue'
import Section from '@/components/Section.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { NativeSelect } from '@/components/ui/native-select'
import type { Contact, Contacts, Follow, Group } from '@/lib/contacts'
import {
  blank,
  findGroups,
  followNextcloud,
  loadContacts,
  merge,
  phoneKey,
  sendContacts,
  SOURCE,
  toCards,
} from '@/lib/contacts'
import { api } from '@/lib/api'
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
const gone = computed(() => Object.entries(all.value || {}).filter(([, c]) => c.left))
const keepGone = (l: [string, Contact][]) =>
  apply(
    Object.fromEntries(
      l.map(([i, c]) => [i, { ...c, left: false, nc: [], sources: c.sources.filter(x => x !== SOURCE) }]),
    ),
    [],
    l.length > 1 ? `Kept ${l.length} contacts here.` : `Kept ${l[0][1].name} here.`,
  )
const dropGone = (l: [string, Contact][]) =>
  apply(
    {},
    l.map(([i]) => i),
    l.length > 1 ? `Removed ${l.length} contacts.` : `Removed ${l[0][1].name}.`,
  )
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
        (!s ||
          (number && c.phones.some(p => (phoneKey(p.v) || p.v.replace(/\D/g, '')).includes(number))) ||
          [c.name, c.org, c.note, ...c.phones.map(p => p.v), ...c.emails.map(m => m.v)]
            .join('\n')
            .toLowerCase()
            .includes(s)),
    )
    .sort((a, b) => a.name.localeCompare(b.name))
})
const first = (n: string) => ([...n.replace(/[^\p{L}\p{N}]/gu, '')][0] || '?').toUpperCase()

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

/* duplicates */
const leftOut = ref<Record<string, boolean>>({})
const names = ref<Record<string, string>>({})
const showGroups = ref(20)
const key = (g: Group) => g.ids.join()
const chosen = (g: Group) => g.ids.filter(i => !leftOut.value[key(g) + i])
const mergeGroup = (g: Group) => {
  const l = chosen(g)
  return apply(
    {
      [l[0]]: merge(
        l.map(i => all.value![i]),
        names.value[key(g)],
      ),
    },
    l.slice(1),
    `Merged ${l.length} into ${names.value[key(g)] || merge(l.map(i => all.value![i])).name}.`,
  )
}
const split = (g: Group) =>
  apply(
    Object.fromEntries(
      g.ids.map(i => [
        i,
        { ...all.value![i], apart: [...new Set([...all.value![i].apart, ...g.ids.filter(x => x !== i)])] },
      ]),
    ),
    [],
    'They stay separate, and are not shown as duplicates again.',
  )
const certain = computed(() => groups.value.filter(g => g.sure && g.same))
const mergeCertain = async () => {
  const l = certain.value
  const drop = l.flatMap(g => g.ids.slice(1))
  if (
    await confirm({
      title: `Merge ${l.length} ${l.length > 1 ? 'groups' : 'group'}?`,
      text: 'Only those with the same name and the same number or mail address. Everything they have is kept in one contact, and you can undo it right after.',
      yes: 'Merge',
    })
  )
    apply(
      Object.fromEntries(l.map(g => [g.ids[0], merge(g.ids.map(i => all.value![i]))])),
      drop,
      `Merged ${l.length} ${l.length > 1 ? 'groups' : 'group'}.`,
    )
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
const write = () => {
  const l = filter.value.startsWith('s:') ? rows.value : Object.values(all.value!)
  const a = document.createElement('a')
  a.href = URL.createObjectURL(new Blob([toCards(l)], { type: 'text/vcard' }))
  a.download = `contacts-${today()}.vcf`
  a.click()
  setTimeout(() => URL.revokeObjectURL(a.href), 10000)
}
</script>

<template>
  <div class="grid gap-5">
    <PageHeader title="Contacts">
      <template v-if="all">
        <Button v-if="total" variant="secondary" @click="write"><Download />Export</Button>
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

      <Section v-if="filter === 'left'" title="Gone from Nextcloud">
        <p class="px-2 text-sm text-muted-foreground">
          They were deleted there, or on a phone. Choose what happens to them here.
        </p>
        <div class="divided mt-2">
          <div v-for="[i, c] in gone" :key="i" class="flex flex-wrap items-center gap-3 px-2 py-2">
            <span class="min-w-0 flex-1 basis-48 wrap-anywhere"
              >{{ c.name
              }}<span class="block text-sm text-muted-foreground">{{
                [...c.phones, ...c.emails].map(x => x.v).join(', ') || 'No number or mail address'
              }}</span></span
            >
            <span class="flex gap-2"
              ><Button
                size="sm"
                variant="secondary"
                :disabled="busy"
                :aria-label="`Keep ${c.name}`"
                @click="keepGone([[i, c]])"
                >Keep</Button
              ><Button
                size="sm"
                variant="secondary"
                :disabled="busy"
                :aria-label="`Remove ${c.name}`"
                @click="dropGone([[i, c]])"
                >Remove</Button
              ></span
            >
          </div>
        </div>
        <div v-if="gone.length > 1" class="mt-3 flex flex-wrap gap-2 px-2">
          <Button size="sm" variant="secondary" :disabled="busy" @click="keepGone(gone)">Keep all</Button
          ><Button size="sm" variant="secondary" :disabled="busy" @click="dropGone(gone)">Remove all</Button>
        </div>
      </Section>
      <template v-else-if="filter === 'twice'">
        <EmptyState
          v-if="!groups.length"
          art="phone"
          title="No duplicates"
          text="Nobody shares a number, a mail address or a name."
        />
        <div
          v-if="certain.length"
          class="flex flex-wrap items-center justify-between gap-3 rounded-lg border bg-card p-4"
        >
          <p class="min-w-0 flex-1 basis-60">
            {{ certain.length }} {{ certain.length > 1 ? 'groups have' : 'group has' }} the same name and the same
            number or mail address.
          </p>
          <Button :disabled="busy" @click="mergeCertain"
            ><GitMerge />Merge {{ certain.length > 1 ? 'all of them' : 'it' }}</Button
          >
        </div>
        <div class="grid items-start gap-5 xl:grid-cols-2">
          <Section v-for="g in groups.slice(0, showGroups)" :key="key(g)" :title="g.why">
            <div class="divided">
              <label
                v-for="i in g.ids"
                :key="i"
                class="flex cursor-pointer items-start gap-3 rounded-md px-2 py-2 hover:bg-accent/40"
              >
                <Checkbox
                  class="mt-1"
                  :model-value="!leftOut[key(g) + i]"
                  @update:model-value="leftOut[key(g) + i] = !$event"
                />
                <span class="min-w-0 flex-1 wrap-anywhere"
                  >{{ all[i].name
                  }}<span class="block text-sm text-muted-foreground">{{
                    [...all[i].phones, ...all[i].emails].map(x => x.v).join(', ') || 'No number or mail address'
                  }}</span
                  ><span v-if="all[i].org" class="block text-sm text-muted-foreground">{{ all[i].org }}</span></span
                >
                <span class="flex max-w-2/5 flex-wrap justify-end gap-1"
                  ><Badge v-for="s in all[i].sources" :key="s" variant="secondary">{{ s }}</Badge></span
                >
              </label>
            </div>
            <div class="mt-3 flex flex-wrap items-center gap-2 px-2">
              <Button size="sm" :disabled="busy || chosen(g).length < 2" @click="mergeGroup(g)"
                ><GitMerge />Merge {{ chosen(g).length }}</Button
              >
              <Button size="sm" variant="secondary" :disabled="busy" @click="split(g)">Not the same</Button>
              <div v-if="new Set(g.ids.map(i => all![i].name)).size > 1" class="w-full sm:ml-auto sm:w-56">
                <NativeSelect
                  :model-value="names[key(g)] || merge(g.ids.map(i => all![i])).name"
                  aria-label="Name to keep"
                  @update:model-value="names[key(g)] = String($event)"
                  ><option v-for="n in new Set(g.ids.map(i => all![i].name))" :key="n" :value="n">
                    {{ n }}
                  </option></NativeSelect
                >
              </div>
            </div>
          </Section>
        </div>
        <Button v-if="groups.length > showGroups" variant="secondary" class="mx-auto" @click="showGroups += 20"
          >Show more</Button
        >
      </template>

      <template v-else>
        <div v-if="rows.length" class="fluid-grid gap-3 [--min:21rem]">
          <div
            v-for="c in rows.slice(0, room)"
            :key="c.id"
            class="relative flex items-center gap-3 rounded-lg border bg-card p-3 hover:bg-accent/40"
          >
            <span
              class="grid size-11 shrink-0 place-items-center rounded-full bg-secondary text-lg font-bold text-secondary-foreground"
              aria-hidden="true"
              >{{ first(c.name) }}</span
            >
            <span class="min-w-0 flex-1"
              ><button
                type="button"
                class="text-left outline-none wrap-anywhere after:absolute after:inset-0 after:rounded-lg focus-visible:after:ring-3 focus-visible:after:ring-ring/50"
                @click="show(c.id)"
              >
                {{ c.name }}</button
              ><span class="block text-sm text-muted-foreground wrap-anywhere">{{
                c.phones[0]?.v || c.emails[0]?.v || c.org || 'No number'
              }}</span></span
            >
            <span class="relative z-1 flex">
              <Button
                v-if="c.phones[0]"
                as="a"
                :href="'tel:' + c.phones[0].v.replace(/[^+\d*#]/g, '')"
                size="icon"
                variant="ghost"
                :aria-label="`Call ${c.name}`"
                ><Phone
              /></Button>
              <Button
                v-if="c.emails[0]"
                as="a"
                :href="'mailto:' + encodeURIComponent(c.emails[0].v)"
                size="icon"
                variant="ghost"
                :aria-label="`Mail ${c.name}`"
                ><Mail
              /></Button>
            </span>
          </div>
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
      :is-new="!!draft"
      :busy="busy"
      @close="close"
      @save="save"
      @remove="remove"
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
