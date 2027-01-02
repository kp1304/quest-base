<script setup lang="ts">
import { Check, KeyRound, LogOut, Monitor, Pencil, Smartphone } from '@lucide/vue'
import { computed, onMounted, ref, watch } from 'vue'
import Art from '@/components/Art.vue'
import PageHeader from '@/components/PageHeader.vue'
import PasskeyDialog from '@/components/dialogs/PasskeyDialog.vue'
import Section from '@/components/Section.vue'
import AiPanel from '@/components/AiPanel.vue'
import ChatLink from '@/components/ChatLink.vue'
import PushPanel from '@/components/PushPanel.vue'
import AppDialog from '@/components/AppDialog.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Field, FieldError, FieldLabel } from '@/components/ui/field'
import { Item, ItemActions, ItemContent, ItemDescription, ItemMedia, ItemTitle } from '@/components/ui/item'
import { Input } from '@/components/ui/input'
import { api } from '@/lib/api'
import { ToggleGroup, ToggleGroupItem } from '@/components/ui/toggle-group'
import { Textarea } from '@/components/ui/textarea'
import { AREAS, clock, dayOf } from '@/lib/model'
import type { PasskeyList } from '@/lib/passkeys'
import { canPasskey, listPasskeys, removePasskey } from '@/lib/passkeys'
import { area, goTo } from '@/lib/route'
import { app, backup, fail, restore, say, signOut } from '@/lib/store'
import type { Side } from '@/lib/ui'
import { confirm, ICON_STYLES, iconStyle, openDialog, setIconStyle, setSkin, skins, THEMES, ui } from '@/lib/ui'

const version = __APP_VERSION__
/* whose theme you are choosing: starts with the side you are on */
const side = ref(area.value as Side)
const other = computed<Side>(() => (side.value === 'work' ? 'personal' : 'work'))
watch(area, a => (side.value = a as Side))
const keys = ref<PasskeyList['passkeys']>([])
const load = () => app.mode === 'server' && listPasskeys().then(j => (keys.value = j.passkeys), fail)
onMounted(load)
watch(() => app.mode, load)
const remove = async (k: { id: string; name: string }) => {
  if (
    await confirm({
      title: `Remove ${k.name}?`,
      text: 'It can no longer sign in, and every other device is signed out.',
      yes: 'Remove',
      danger: true,
    })
  )
    removePasskey(k.id).then(j => {
      keys.value = j.passkeys
      app.passkeys = j.passkeys.length
      say('Passkey removed, and every other device is signed out.')
    }, fail)
}
interface Device {
  id: string
  name: string
  device: string
  address: string
  created_at: number
  seen_at: number
  mine: number
}
const devices = ref<Device[]>([])
const renaming = ref<Device>()
const label = ref('')
const loadDevices = () => app.mode === 'server' && api({ op: 'sessions' }).then(l => (devices.value = l), fail)
onMounted(loadDevices)
watch(() => app.mode, loadDevices)
const openRename = (d: Device) => {
  renaming.value = d
  label.value = d.name
}
const rename = () =>
  api({ op: 'session_name', id: renaming.value!.id, name: label.value }).then(l => {
    devices.value = l
    renaming.value = undefined
  }, fail)
const signOff = async (d: Device) => {
  if (
    await confirm({
      title: `Sign out ${d.name || d.device}?`,
      text: 'It has to sign in again to open your base. Lost it? Then remove its passkey above as well.',
      yes: 'Sign out',
      danger: true,
    })
  )
    api({ op: 'session_off', id: d.id }).then(l => {
      devices.value = l
      say('That device is signed out.')
    }, fail)
}
const everywhere = async () => {
  if (
    await confirm({
      title: 'Sign out on every device?',
      text: 'This one too. You then sign in again with a passkey, or your password and code.',
      yes: 'Sign out everywhere',
      danger: true,
    })
  )
    signOut(true)
}
const paste = ref('')
const error = ref('')
const copy = () =>
  navigator.clipboard.writeText(backup()).then(
    () => say('Copied everything.'),
    () => {
      paste.value = backup()
      say('Copy the text from the box.')
    },
  )
const loadBackup = () => {
  error.value = ''
  try {
    restore(paste.value)
    paste.value = ''
  } catch {
    error.value = 'That does not look like a backup from this page.'
  }
}
</script>

<template>
  <div class="grid gap-5">
    <PageHeader title="Settings" />
    <div class="fluid-grid gap-5 [--min:26rem]">
      <Section title="Theme" description="Personal and work each have their own, so you see at once where you are.">
        <ToggleGroup
          type="single"
          variant="outline"
          class="mx-2 mb-3"
          aria-label="Theme for"
          :model-value="side"
          @update:model-value="$event && (side = $event as Side)"
          ><ToggleGroupItem
            v-for="k in ['personal', 'work']"
            :key="k"
            :value="k"
            class="h-9 px-3 data-[state=on]:bg-primary data-[state=on]:text-primary-foreground pointer-coarse:h-11"
            >{{ AREAS[k] }}</ToggleGroupItem
          ></ToggleGroup
        >
        <div role="radiogroup" :aria-label="`Theme for ${AREAS[side]}`" class="fluid-grid gap-3 px-2 [--min:9.5rem]">
          <button
            v-for="t in THEMES"
            :key="t.id"
            type="button"
            role="radio"
            :aria-checked="skins[side] === t.id"
            :data-skin="t.id"
            class="grid gap-2 rounded-lg border-2 border-border bg-background p-2 text-left text-foreground outline-none hover:border-ring focus-visible:ring-3 focus-visible:ring-ring aria-checked:border-primary"
            @click="setSkin(t.id, side)"
          >
            <span class="flex h-12 overflow-hidden rounded-md" aria-hidden="true"
              ><span class="w-1/4" :style="{ background: t.bar }" /><span
                class="flex flex-1 items-end gap-1.5 bg-hero p-1.5"
                ><i class="h-4 flex-1 rounded-sm bg-card" /><i class="h-4 flex-1 rounded-sm bg-primary" /></span
            ></span>
            <span class="px-1 text-sm"
              ><b class="flex items-center gap-1.5">{{ t.name }}<Check v-if="skins[side] === t.id" class="size-4" /></b
              >{{ skins[other] === t.id ? `Used for ${AREAS[other]}` : t.about }}</span
            >
          </button>
        </div>
      </Section>
      <Section title="Icons" description="How your devices and drives look, on this device.">
        <div role="radiogroup" aria-label="Icons for devices and drives" class="fluid-grid gap-3 px-2 [--min:11rem]">
          <button
            v-for="s in ICON_STYLES"
            :key="s.id"
            type="button"
            role="radio"
            :aria-checked="iconStyle === s.id"
            class="grid gap-2 rounded-lg border-2 border-border bg-background p-2 text-left outline-none hover:border-ring focus-visible:ring-3 focus-visible:ring-ring aria-checked:border-primary"
            @click="setIconStyle(s.id)"
          >
            <span class="flex h-14 items-center justify-around gap-1 rounded-md bg-spot p-1.5" aria-hidden="true"
              ><Art
                v-for="n in ['laptop', 'network', 'hdd']"
                :key="n"
                :name="n"
                :look="s.id"
                class="h-full min-w-0 flex-1"
            /></span>
            <span class="px-1 text-sm"
              ><b class="flex items-center gap-1.5">{{ s.name }}<Check v-if="iconStyle === s.id" class="size-4" /></b
              >{{ s.by }}</span
            >
          </button>
        </div>
        <p class="px-2 pt-3 text-sm text-muted-foreground">
          Cloud logos and the parts inside a computer stay the same.
          <a href="/icon-licenses.txt" target="_blank" rel="noopener" class="underline underline-offset-4"
            >Who made these icons</a
          >
        </p>
      </Section>
      <Section title="Personal or work" description="Change what belongs to which side, many things at once."
        ><Button variant="secondary" class="mx-2" @click="goTo('sort')">Sort my things</Button></Section
      >
      <template v-if="app.mode === 'server'">
        <PushPanel />
        <AiPanel />
        <ChatLink />
        <Section
          title="Passkeys"
          description="Sign in with your fingerprint, face or PIN. Add one on each device you use."
        >
          <template v-if="canPasskey()" #action
            ><Button size="sm" @click="openDialog('passkey')"><KeyRound />Add a passkey</Button></template
          >
          <p v-if="!canPasskey()" class="px-2 text-muted-foreground">
            This browser cannot make passkeys. Open this page over https in a recent browser.
          </p>
          <div class="divided">
            <Item v-for="k in keys" :key="k.id" size="sm" class="px-2">
              <ItemContent
                ><ItemTitle class="text-base">{{ k.name }}</ItemTitle
                ><ItemDescription
                  >Added {{ dayOf(k.created_at) }},
                  {{ k.used_at ? 'last used ' + dayOf(k.used_at) : 'not used yet' }}</ItemDescription
                ></ItemContent
              >
              <ItemActions
                ><Button size="sm" variant="ghost" :aria-label="`Remove ${k.name}`" @click="remove(k)"
                  >Remove</Button
                ></ItemActions
              >
            </Item>
            <p v-if="!keys.length" class="px-2 py-2 text-muted-foreground">No passkeys yet.</p>
          </div>
        </Section>
        <Section
          title="Signed-in devices"
          description="Everything that can open your base. Give each one a name you recognise."
        >
          <div class="divided">
            <Item v-for="d in devices" :key="d.id" size="sm" class="px-2">
              <ItemMedia
                ><component
                  :is="/iPhone|iPad|Android/.test(d.device) ? Smartphone : Monitor"
                  class="size-6 text-muted-foreground"
              /></ItemMedia>
              <ItemContent class="min-w-0"
                ><ItemTitle class="flex-wrap text-base wrap-anywhere"
                  >{{ d.name || d.device || 'Unknown device'
                  }}<Badge v-if="d.mine" variant="success">This one</Badge></ItemTitle
                ><ItemDescription class="line-clamp-none">{{
                  [
                    d.name && d.device,
                    d.mine ? '' : d.seen_at ? `last used ${clock(d.seen_at)}` : '',
                    `signed in ${dayOf(d.created_at)}`,
                    d.address.includes('.') && `from ${d.address}`,
                  ]
                    .filter(Boolean)
                    .join(', ')
                }}</ItemDescription></ItemContent
              >
              <ItemActions
                ><Button size="icon" variant="ghost" :aria-label="`Rename ${d.name || d.device}`" @click="openRename(d)"
                  ><Pencil /></Button
                ><Button
                  v-if="!d.mine"
                  size="sm"
                  variant="ghost"
                  :aria-label="`Sign out ${d.name || d.device}`"
                  @click="signOff(d)"
                  >Sign out</Button
                ></ItemActions
              >
            </Item>
          </div>
        </Section>
        <Section title="Sign out"
          ><div class="flex flex-wrap gap-2 px-2">
            <Button variant="secondary" @click="signOut()"><LogOut />Sign out</Button
            ><Button variant="destructive" @click="everywhere">Sign out on every device</Button>
          </div></Section
        >
      </template>
      <Section
        v-if="app.standby"
        title="Standby"
        description="A second server that keeps copies of everything and can take over."
      >
        <p class="px-2">
          {{
            app.standby.good
              ? `Newest copy it started and checked: ${clock(app.standby.good)}.`
              : 'It has no good copy yet.'
          }}
        </p>
        <p v-if="app.standby.error" class="px-2 text-warning wrap-anywhere">
          The last try did not work: {{ app.standby.error }}.
        </p>
      </Section>
      <Section
        title="Backup"
        description="Copy puts everything on your clipboard. Loading a backup adds its items, and overwrites ones with the same id."
      >
        <form class="grid gap-3 px-2" novalidate @submit.prevent="loadBackup">
          <Button type="button" variant="secondary" class="w-fit" @click="copy">Copy everything</Button>
          <Field :data-invalid="!!error || undefined"
            ><FieldLabel for="paste">Paste a backup</FieldLabel
            ><Textarea
              id="paste"
              v-model="paste"
              rows="3"
              class="max-h-48"
              spellcheck="false"
              :aria-invalid="!!error || undefined"
            /><FieldError v-if="error">{{ error }}</FieldError></Field
          >
          <Button type="submit" variant="secondary" class="w-fit" :disabled="!paste">Load backup</Button>
        </form>
      </Section>
    </div>
    <p class="text-sm text-muted-foreground">Quest base version {{ version }}</p>
    <AppDialog
      v-if="renaming"
      open
      title="Name this device"
      :description="renaming.device"
      @close="renaming = undefined"
    >
      <form id="device" @submit.prevent="rename">
        <Field class="gap-1.5"
          ><FieldLabel for="device-name">Name</FieldLabel
          ><Input id="device-name" v-model="label" maxlength="60" placeholder="infy, at work" autocomplete="off"
        /></Field>
      </form>
      <template #footer
        ><Button type="submit" form="device">Save</Button
        ><Button type="button" variant="secondary" @click="renaming = undefined">Cancel</Button></template
      >
    </AppDialog>
    <PasskeyDialog v-if="ui.dialog === 'passkey'" @added="keys = $event.passkeys" />
  </div>
</template>
