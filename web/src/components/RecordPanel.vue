<script setup lang="ts">
// The only place where an item is added, viewed or edited. Which one it is comes from the address.
import { BellRing, Check, Copy, Link, MapPin, Pencil, RefreshCw, RotateCcw, Smartphone, Trash2 } from '@lucide/vue'
import { computed, nextTick, reactive, ref, watch } from 'vue'
import Art from '@/components/Art.vue'
import CopyField from '@/components/CopyField.vue'
import DataField from '@/components/DataField.vue'
import ItemRow from '@/components/ItemRow.vue'
import Meter from '@/components/Meter.vue'
import PartCard from '@/components/PartCard.vue'
import StatusBadge from '@/components/StatusBadge.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { FieldError } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from '@/components/ui/sheet'
import { api } from '@/lib/api'
import { FIELDS, getField, setField } from '@/lib/fields'
import { modelName, partsOf, size } from '@/lib/hardware'
import type { Item, Row } from '@/lib/model'
import {
  cap,
  clean,
  isDone,
  isTermed,
  NUDGE_TEXT,
  nudgeDates,
  PUB,
  readDate,
  SIDED,
  today,
  TYPE_NAME,
  uid,
} from '@/lib/model'
import { howToUpdate, setOff, updateText } from '@/lib/servers'
import { canSsh, readAddress, sshCommand, withPort } from '@/lib/ssh'
import { area, closePanel, newItem, openItem, panelOpen, preset, route } from '@/lib/route'
import {
  app,
  checkKey,
  fail,
  HELPER_VERSION,
  linkedTo,
  nameOf,
  phoneOf,
  removeItem,
  renew,
  saveItem,
  say,
  scanPhone,
  tickStep,
  toggleDone,
} from '@/lib/store'
import { confirm, openDialog } from '@/lib/ui'

const editing = computed(() => route.mode !== 'view')
const saved = computed((): Item | undefined => app.items[route.id])
const open = computed(
  () =>
    app.ready &&
    panelOpen() &&
    (route.mode === 'new' ? !!FIELDS[route.type] : !!saved.value && !!FIELDS[saved.value.t]),
)
const draft = ref<any>({})
const errors = reactive<Record<string, string>>({})
let before = ''
let newId = ''

watch(
  [() => route.id, () => route.mode, () => route.type, () => app.ready],
  () => {
    for (const k in errors) delete errors[k]
    if (route.mode === 'new' && FIELDS[route.type]) {
      draft.value = { ...clean(route.type, { ...preset(), name: ' ' }), ...preset(), name: preset().name || '' }
      newId = uid()
    } else if (route.mode === 'edit' && saved.value) {
      draft.value = JSON.parse(JSON.stringify({ ...saved.value, ...preset() }))
    }
    before = JSON.stringify(draft.value)
  },
  { immediate: true },
)
// an address of something that no longer exists
watch([() => app.ready, saved, () => route.id], () => {
  if (app.ready && route.id && !saved.value) closePanel()
})

const v = computed((): any => (editing.value ? draft.value : saved.value || {}))
const type = computed(() => v.value.t || route.type)
const fields = computed(() => (FIELDS[type.value] || []).filter(f => !f.show || f.show(v.value)))
const parts = computed(() => (type.value === 'asset' && v.value.hw ? partsOf(v.value) : []))
const vols = computed(() =>
  ((type.value === 'asset' && v.value.hw?.vols) || [])
    .filter((x: any) => x.gb)
    .map((x: any) => ({ ...x, used: (1 - x.free / x.gb) * 100 })),
)
const virtual = computed(() =>
  (v.value.hw?.gpus || [])
    .filter((g: any) => g.virtual)
    .map((g: any) => g.name)
    .join(', '),
)
const linked = computed(() => (type.value === 'asset' && route.id ? linkedTo(route.id) : []))
const helper = computed(() => (type.value === 'asset' ? app.helpers.find(h => h.host === v.value.host) : undefined))
const termux = computed(() => type.value === 'asset' && !!phoneOf(v.value)?.termux)
const finishable = computed(() => type.value === 'quest' || type.value === 'upkeep')
const finished = computed(() => isDone(v.value) || !!v.value.closed)
const about = computed(() =>
  type.value !== 'asset' || route.mode === 'new'
    ? ''
    : [modelName(v.value), v.value.scanned && 'scanned ' + v.value.scanned, v.value.auto && 'found by a scan']
        .filter(Boolean)
        .join(', '),
)
const kindName = computed(() =>
  type.value !== 'asset'
    ? TYPE_NAME[type.value] || ''
    : ({ license: 'licence', domain: 'domain' } as Record<string, string>)[v.value.kind] || 'gear',
)
const art = computed(() =>
  type.value === 'quest' ? 'quest' : type.value === 'upkeep' ? 'cron' : type.value === 'key' ? 'license' : v.value.kind,
)

const save = async () => {
  for (const k in errors) delete errors[k]
  const d = draft.value
  if (type.value === 'key') {
    if (/PRIVATE KEY/.test(d.pub)) {
      d.pub = ''
      errors.pub = 'That is a private key, so it was not saved. Paste the line from the file that ends in .pub.'
    } else {
      const m = PUB.exec((d.pub || '').trim())
      if (!m) errors.pub = 'That does not look like a public key. It should start with ssh-ed25519, ssh-rsa or similar.'
      else if (!d.name.trim()) d.name = m[3] || m[1]
    }
  }
  if (d.url && !/^https?:\/\//.test(d.url)) errors.url = 'The address should start with https:// or http://'
  if (d.ssh) d.ssh = withPort(d, d.ssh)
  if (d.ssh?.trim() && !readAddress(d.ssh)) errors.ssh = 'Write it as user@address, or user@address:port.'
  for (const f of fields.value)
    if (f.kind === 'date' && getField(d, f.key) && !readDate(getField(d, f.key)))
      errors[f.key] = 'Write it as yyyy-mm-dd, like 2027-03-14.'
  if (!d.name?.trim()) errors.name = 'Give it a name first.'
  if (Object.keys(errors).length) {
    await nextTick()
    return document.querySelector<HTMLElement>('[data-slot=sheet-content] [aria-invalid=true]')?.focus()
  }
  // Where it goes is where you are. Something linked follows what it is linked to.
  if (SIDED.includes(type.value) && !d.area && !d.asset) d.area = area.value
  const id = route.id || newId
  saveItem(id, type.value, d, route.mode === 'new')
  openItem(id)
}
const leave = async (then: () => void) => {
  if (
    editing.value &&
    JSON.stringify(draft.value) !== before &&
    !(await confirm({
      title: 'Leave without saving?',
      text: 'What you changed here will be lost.',
      yes: 'Leave',
      danger: true,
    }))
  )
    return
  then()
}
const cancel = () => leave(() => (route.id ? openItem(route.id) : closePanel()))
const remove = async () => {
  if (
    await confirm({
      title: `Delete ${v.value.name}?`,
      text:
        type.value === 'asset' && linked.value.length
          ? 'Its reminders and services stay, but are no longer linked to it. You can undo this right after.'
          : 'You can undo this right after.',
      yes: 'Delete',
      danger: true,
    })
  ) {
    const id = route.id
    closePanel()
    removeItem(id)
  }
}
const copy = (text: string, message: string) =>
  navigator.clipboard.writeText(text).then(
    () => say(message),
    () => fail('This browser does not allow copying here.'),
  )
const rescan = () =>
  api({ op: 'scan', host: helper.value!.host }).then(
    () => say(`Asked ${helper.value!.host} for a new scan. It arrives here when ready.`),
    fail,
  )
const reload = (key: string, x: any) => {
  setField(draft.value, key, x)
  if (errors[key]) delete errors[key]
}
</script>

<template>
  <Sheet :open="open" @update:open="$event || leave(closePanel)">
    <SheetContent
      class="w-full gap-0 bg-card"
      :class="parts.length ? 'sm:max-w-[min(90vw,48rem)] 2xl:max-w-6xl' : 'sm:max-w-xl 2xl:max-w-2xl'"
      @open-auto-focus="editing || $event.preventDefault()"
    >
      <form class="flex h-full flex-col" novalidate autocomplete="off" @submit.prevent="save">
        <SheetHeader class="flex-row items-start gap-6 border-b p-5 pr-12 text-left">
          <span class="grid h-20 w-24 shrink-0 place-items-center rounded-lg bg-spot p-2"
            ><Art :name="art" class="size-full"
          /></span>
          <div class="grid min-w-0 flex-1 gap-0.5">
            <SheetDescription class="text-sm"
              >{{ route.mode === 'new' ? 'New ' : route.mode === 'edit' ? 'Edit ' : ''
              }}{{ route.mode === 'view' ? cap(kindName) : kindName }}</SheetDescription
            >
            <SheetTitle
              :class="editing && 'sr-only'"
              class="-ml-3 min-h-11 border border-transparent px-3 py-1.5 text-xl leading-snug wrap-anywhere"
              >{{ v.name || 'New ' + kindName }}</SheetTitle
            >
            <Input
              v-if="editing"
              v-model="draft.name"
              name="name"
              aria-label="Name"
              placeholder="Name"
              maxlength="160"
              required
              class="-ml-3 h-11 px-3 text-xl font-bold md:text-xl"
              :aria-invalid="!!errors.name || undefined"
              @update:model-value="delete errors.name"
            />
            <FieldError v-if="errors.name">{{ errors.name }}</FieldError>
            <div class="flex min-h-6 flex-wrap items-center gap-2 text-sm text-muted-foreground">
              <StatusBadge v-if="route.mode !== 'new' && (type !== 'asset' || isTermed(v))" :item="v" />
              <Badge v-if="helper" :variant="helper.online ? 'success' : 'secondary'">{{
                helper.online ? 'Online' : 'Offline'
              }}</Badge>
              {{ about }}
            </div>
          </div>
        </SheetHeader>

        <div class="grid flex-1 content-start gap-6 overflow-y-auto overscroll-contain p-5" tabindex="-1">
          <div class="grid items-start gap-4 min-[22rem]:grid-cols-2" :class="{ '2xl:grid-cols-4': parts.length }">
            <DataField
              v-for="f in fields"
              :key="f.key"
              :field="f"
              :editing="editing"
              :error="errors[f.key]"
              :model-value="f.kind === 'steps' ? v.steps || [] : getField(v, f.key)"
              @update:model-value="reload(f.key, $event)"
              @tick="(i, d) => tickStep(route.id, i, d)"
            />
          </div>

          <section v-if="parts.length" class="grid gap-3">
            <h3 class="text-lg font-bold">Inside</h3>
            <div class="grid grid-cols-2 gap-3 md:grid-cols-3 2xl:grid-cols-5">
              <PartCard v-for="(p, i) in parts" :key="i" :part="p" />
            </div>
            <p v-if="virtual" class="text-sm text-muted-foreground">Virtual display, not a real card: {{ virtual }}</p>
          </section>
          <section v-if="vols.length" class="grid gap-3">
            <h3 class="text-lg font-bold">Space used</h3>
            <div v-for="x in vols" :key="x.name" class="grid gap-1 text-sm">
              <div class="flex justify-between gap-3">
                <span class="wrap-anywhere">{{ x.name }}</span><span class="shrink-0"
                  >{{ size(x.free) }} free of {{ size(x.gb) }}</span
                >
              </div>
              <Meter :value="x.used" :label="`${x.name} used`" :tone="x.used >= 90 ? 'destructive' : 'shelf'" />
            </div>
          </section>

          <p
            v-if="route.mode === 'view' && nudgeDates(v as Item).length"
            class="flex items-start gap-2 text-sm text-muted-foreground"
          >
            <BellRing class="mt-0.5 size-4 shrink-0" />Your base reminds you {{ NUDGE_TEXT }} before, on the dashboard:
            {{
              nudgeDates(v as Item)
                .filter(d => d >= today())
                .join(', ') || 'all of them have passed'
            }}.
          </p>
          <section v-if="route.mode === 'view' && type === 'key' && v.every" class="grid gap-2">
            <h3 class="text-lg font-bold">How to replace it</h3>
            <p>
              The helper on {{ nameOf(v.asset) || 'that device' }} can make a new key and put it everywhere this one
              opens.
            </p>
            <Button type="button" variant="secondary" class="w-fit" @click="openDialog('renew', v.asset)"
              ><RefreshCw />Show me how</Button
            >
            <p class="text-sm text-muted-foreground">
              Still in use and safe? Press Checked today, and the reminder starts again.
            </p>
          </section>

          <section v-if="route.mode === 'view' && v.updates" class="grid gap-2">
            <h3 class="text-lg font-bold">Updates</h3>
            <p>
              {{ cap(updateText(v)) || 'Nothing is waiting.'
              }}<template v-if="v.scanned"> Looked at on {{ v.scanned }}.</template>
            </p>
            <template v-if="v.updates.all">
              <CopyField
                v-if="howToUpdate(v).command"
                :label="`To install them, paste this in a terminal on ${v.name}`"
                :text="howToUpdate(v).command!"
              />
              <p class="text-sm text-muted-foreground">{{ howToUpdate(v).text }} Afterwards, press Scan now.</p>
            </template>
            <details v-if="v.updates.names.length" class="text-sm">
              <summary
                class="w-fit cursor-pointer rounded-sm outline-none focus-visible:ring-3 focus-visible:ring-ring"
              >
                Which ones
              </summary>
              <p class="mt-2 max-h-48 overflow-y-auto wrap-anywhere text-muted-foreground" tabindex="0">
                {{ v.updates.names.join(', ')
                }}<template v-if="v.updates.all > v.updates.names.length">
                  and {{ v.updates.all - v.updates.names.length }} more</template
                >
              </p>
            </details>
          </section>
          <label
            v-if="route.mode === 'view' && type === 'service' && ['stopped', 'failed'].includes(v.state)"
            class="flex min-h-10 items-center gap-3"
            ><Checkbox :model-value="!!v.off" @update:model-value="setOff({ id: route.id, ...v } as Row, !!$event)" />It
            is off on purpose</label
          >

          <section v-if="route.mode === 'view' && type === 'asset'" class="grid gap-2">
            <h3 class="text-lg font-bold">On this machine</h3>
            <div v-if="linked.length" class="-mx-2 divided">
              <ItemRow v-for="x in linked" :key="x.id" :item="x" show-type />
            </div>
            <p v-else class="text-muted-foreground">No reminders, services or keys linked yet.</p>
            <Button
              type="button"
              variant="secondary"
              size="sm"
              class="w-fit"
              @click="newItem('upkeep', { asset: route.id })"
              >Add a reminder</Button
            >
          </section>
        </div>

        <SheetFooter
          class="flex-row flex-wrap items-center border-t p-4 px-5 pb-[max(1rem,env(safe-area-inset-bottom))]"
        >
          <template v-if="editing">
            <Button type="submit">Save</Button>
            <Button type="button" variant="secondary" @click="cancel">Cancel</Button>
            <Button v-if="route.mode === 'edit'" type="button" variant="destructive" class="ml-auto" @click="remove"
              ><Trash2 />Delete</Button
            >
          </template>
          <template v-else>
            <Button type="button" @click="openItem(route.id, 'edit')"><Pencil />Edit</Button>
            <Button v-if="finishable" type="button" variant="secondary" @click="toggleDone(route.id)"
              ><component :is="finished ? RotateCcw : Check" />{{
                finished ? 'Reopen' : type === 'quest' ? 'Complete' : 'Mark done'
              }}</Button
            >
            <Button
              v-if="type === 'asset' && isTermed(v) && v.every && ['manual', ''].includes(v.term)"
              type="button"
              variant="secondary"
              @click="renew(route.id)"
              ><RefreshCw />Renewed</Button
            >
            <template v-if="type === 'key'">
              <Button v-if="v.every" type="button" variant="secondary" @click="checkKey(route.id)"
                ><RefreshCw />Checked today</Button
              >
              <Button type="button" variant="secondary" @click="copy(v.pub, 'Copied the public key.')"
                ><Copy />Copy key</Button
              >
              <Button
                type="button"
                variant="secondary"
                @click="
                  copy(
                    `mkdir -p ~/.ssh && chmod 700 ~/.ssh && echo '${v.pub}' >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys`,
                    'Copied. Paste it into a terminal on the server.',
                  )
                "
                ><Copy />Copy command for a server</Button
              >
            </template>
            <template v-if="type === 'asset' && canSsh(v)">
              <Button
                v-if="v.ssh"
                type="button"
                variant="secondary"
                @click="copy(sshCommand(v.ssh), 'Copied. Paste it into a terminal.')"
                ><Copy />Copy SSH command</Button
              >
              <Button type="button" variant="secondary" @click="openDialog('ssh', route.id)"><Link />SSH setup</Button>
            </template>
            <Button v-if="helper && helper.version >= HELPER_VERSION" type="button" variant="secondary" @click="rescan"
              ><RefreshCw />Scan now</Button
            >
            <Button v-else-if="helper" type="button" variant="secondary" @click="openDialog('computer')"
              >Update helper</Button
            >
            <Button
              v-if="app.mode === 'server' && v.kind === 'phone'"
              type="button"
              variant="secondary"
              @click="openDialog('track')"
              ><MapPin />Location</Button
            >
            <Button
              v-if="termux && phoneOf(v)?.seen"
              type="button"
              variant="secondary"
              @click="scanPhone(v).catch(fail)"
              ><RefreshCw />Scan now</Button
            >
            <Button
              v-if="app.mode === 'server' && v.kind === 'phone' && canSsh(v)"
              type="button"
              variant="secondary"
              @click="openDialog('termux', route.id)"
              ><Smartphone />{{ termux ? 'Termux' : 'Scan through Termux' }}</Button
            >
            <Button
              v-if="app.mode === 'server' && v.kind === 'phone' && !termux && !/android/i.test(v.spec?.os || '')"
              type="button"
              variant="secondary"
              @click="openDialog('daily', route.id)"
              ><Smartphone />Daily iPhone updates</Button
            >
          </template>
        </SheetFooter>
      </form>
    </SheetContent>
  </Sheet>
</template>
