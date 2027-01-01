<script setup lang="ts">
// The only place where an item is added, viewed or edited. Which one it is comes from the address.
import { Trash2 } from '@lucide/vue'
import { computed, nextTick, reactive, ref, watch } from 'vue'
import Art from '@/components/Art.vue'
import DataField from '@/components/DataField.vue'
import RecordActions from '@/components/record/RecordActions.vue'
import RecordHardware from '@/components/record/RecordHardware.vue'
import RecordInfo from '@/components/record/RecordInfo.vue'
import StatusBadge from '@/components/StatusBadge.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { FieldError } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { Sheet, SheetContent, SheetDescription, SheetFooter, SheetHeader, SheetTitle } from '@/components/ui/sheet'
import { checkFields, FIELDS, getField, setField } from '@/lib/fields'
import { modelName, partsOf } from '@/lib/hardware'
import type { Item } from '@/lib/model'
import { cap, clean, isTermed, SIDED, TYPE_NAME, uid } from '@/lib/model'
import { area, closePanel, openItem, panelOpen, preset, route } from '@/lib/route'
import { app, linkedTo, removeItem, saveItem, tickStep } from '@/lib/store'
import { confirm } from '@/lib/ui'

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
let before = '' // to see if something was changed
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
const linked = computed(() => (type.value === 'asset' && route.id ? linkedTo(route.id) : []))
const helper = computed(() => (type.value === 'asset' ? app.helpers.find(h => h.host === v.value.host) : undefined))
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
  Object.assign(errors, checkFields(type.value, d))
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
/** A field was changed, so what was wrong with it is not true any more. */
const setValue = (key: string, x: any) => {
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
              @update:model-value="setValue(f.key, $event)"
              @tick="(i, d) => tickStep(route.id, i, d)"
            />
          </div>

          <RecordHardware v-if="type === 'asset' && v.hw" :item="v" :parts="parts" />
          <RecordInfo v-if="route.mode === 'view'" :id="route.id" :item="v" :linked="linked" />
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
          <RecordActions v-else :id="route.id" :item="v" :helper="helper" />
        </SheetFooter>
      </form>
    </SheetContent>
  </Sheet>
</template>
