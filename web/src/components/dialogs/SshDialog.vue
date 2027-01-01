<script setup lang="ts">
// A device as host (who may log in to it) or as client (where it can log in to). Each ends in its own command to paste there.
import { computed, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CopyField from '@/components/CopyField.vue'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Field, FieldDescription, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { NativeSelect } from '@/components/ui/native-select'
import { ToggleGroup, ToggleGroupItem } from '@/components/ui/toggle-group'
import { aliases, canSsh, clientCommand, hostCommand, readAddress, termuxKey, withPort, type System } from '@/lib/ssh'
import { clean, PUB, uid } from '@/lib/model'
import { app, change, gear, isHere, keys, phoneOf } from '@/lib/store'
import { closeDialog, ui } from '@/lib/ui'

const devices = computed(() => gear.value.filter(g => canSsh(g) && isHere(g)))
const names = computed(() => aliases(gear.value))
const id = ref(devices.value.some(d => d.id === ui.arg) ? ui.arg : devices.value[0]?.id || '')
const device = computed(() => app.items[id.value])
const others = computed(() => devices.value.filter(d => d.id !== id.value))
const keysOf = (g: string) => keys.value.filter(k => k.asset === g)
const system = ref<Record<string, System>>({})
const os = computed<System>({
  get: () =>
    device.value?.kind === 'phone'
      ? 'termux'
      : system.value[id.value] || (/windows/i.test(device.value?.spec?.os || '') ? 'windows' : 'unix'),
  set: v => {
    system.value = { ...system.value, [id.value]: v }
  },
})
type Role = 'host' | 'client'
const ROLES: [Role, string, string][] = [
  ['host', 'As host', 'Others log in to it'],
  ['client', 'As client', 'It logs in to others'],
]
/* A server mostly gets visitors and a computer mostly visits, until you choose. */
const picked = ref<Role | ''>('')
const role = computed<Role>(
  () => picked.value || (['server', 'storage'].includes(device.value?.kind) ? 'host' : 'client'),
)
const list = (names: string[]) =>
  names.length < 2 ? names.join('') : `${names.slice(0, -1).join(', ')} and ${names[names.length - 1]}`

/* host */
const allowed = computed((): string[] => device.value?.sshFrom || [])
const allow = (g: string, on: boolean) =>
  change([[id.value, { ...device.value, sshFrom: on ? [...allowed.value, g] : allowed.value.filter(x => x !== g) }]])
const guests = computed(() => others.value.filter(o => keysOf(o.id).length || allowed.value.includes(o.id)))
const keyless = computed(() => others.value.filter(o => !guests.value.includes(o)).map(o => o.name))
/* The command replaces the whole list, so devices ticked on the other side of the site have to stay in it. */
const elsewhere = computed(() =>
  gear.value.filter(
    g => g.id !== id.value && canSsh(g) && !isHere(g) && allowed.value.includes(g.id) && keysOf(g.id).length,
  ),
)
const pubs = computed(() =>
  [...others.value.filter(o => allowed.value.includes(o.id)), ...elsewhere.value].flatMap(o =>
    keysOf(o.id).map(k => k.pub),
  ),
)
const emptied = ref('')

/* client */
const typed = ref<Record<string, string>>({})
const address = (g: string) => typed.value[g] ?? app.items[g]?.ssh ?? ''
const type = (g: string, s: string) => {
  typed.value[g] = s
}
const keep = (g: string) => {
  const s = withPort(app.items[g], address(g))
  typed.value[g] = s
  if ((!s || readAddress(s)) && s !== (app.items[g].ssh || '')) change([[g, { ...app.items[g], ssh: s }]])
}
const wrong = (g: string) => !!address(g).trim() && !readAddress(address(g))
const targets = computed(() =>
  others.value
    .filter(o => readAddress(address(o.id)))
    .map(o => ({ alias: names.value[o.id], address: withPort(o, address(o.id)) })),
)
const command = computed(() =>
  role.value === 'host' ? hostCommand(pubs.value, os.value) : clientCommand(targets.value, os.value),
)
/* A phone that does not scan through Termux cannot send its public key, so somebody pastes it. */
const pasted = ref('')
const refused = ref('')
const addKey = () => {
  const s = pasted.value.trim()
  const m = PUB.exec(s)
  refused.value = /PRIVATE KEY/.test(s)
    ? 'That is a private key, so it was not saved. Copy the line that starts with ssh-ed25519.'
    : m
      ? ''
      : 'That is not a whole public key. It starts with ssh-ed25519.'
  if (refused.value) {
    if (!m) pasted.value = /PRIVATE KEY/.test(s) ? '' : s
    return
  }
  change(
    [[uid(), clean('key', { name: `${device.value.name} ${m![1].replace('ssh-', '')}`, pub: s, asset: id.value })]],
    `Saved the public key of ${device.value.name}.`,
  )
  pasted.value = ''
}
const notIn = computed(() =>
  others.value.filter(o => readAddress(address(o.id)) && !(o.sshFrom || []).includes(id.value)).map(o => o.name),
)
</script>

<template>
  <AppDialog
    open
    title="Connect devices by SSH"
    description="Host and client are separate, and each has its own command. You paste it yourself, so this website never gets into your devices."
    @close="closeDialog"
  >
    <p v-if="devices.length < 2">Add at least two computers or servers to Gear first.</p>
    <template v-else>
      <div class="grid items-start gap-4 min-[24rem]:grid-cols-2">
        <Field class="gap-1.5"
          ><FieldLabel for="ssh-device">Device</FieldLabel
          ><NativeSelect id="ssh-device" v-model="id"
            ><option v-for="d in devices" :key="d.id" :value="d.id">{{ d.name }}</option></NativeSelect
          ></Field
        >
        <Field v-if="os !== 'termux'" class="gap-1.5"
          ><FieldLabel for="ssh-os">It runs</FieldLabel
          ><NativeSelect id="ssh-os" v-model="os"
            ><option value="unix">Linux or Mac</option>
            <option value="windows">Windows</option></NativeSelect
          ></Field
        >
      </div>

      <ToggleGroup
        type="single"
        variant="outline"
        aria-label="Set it up as"
        :spacing="2"
        :model-value="role"
        class="grid w-full grid-cols-2"
        @update:model-value="$event && (picked = $event as Role)"
      >
        <ToggleGroupItem
          v-for="[r, name, about] in ROLES"
          :key="r"
          :value="r"
          class="h-auto min-h-14 flex-col gap-0 bg-card px-3 py-2 whitespace-normal data-[state=on]:border-primary data-[state=on]:bg-primary data-[state=on]:text-primary-foreground"
          ><span class="font-bold">{{ name }}</span
          ><span class="text-sm font-normal">{{ about }}</span></ToggleGroupItem
        >
      </ToggleGroup>

      <p v-if="os === 'termux'" class="text-sm text-muted-foreground">
        On an Android phone this works in the Termux app. Open this page on the phone itself, so you can copy and paste
        there.
      </p>

      <template v-if="role === 'host'">
        <p v-if="os === 'windows'">
          Logging in to Windows needs an SSH server there, and this page cannot set that up. As client it works.
        </p>
        <template v-else>
          <section class="grid gap-2">
            <h3 class="font-bold">Who may log in to {{ device.name }}</h3>
            <label v-for="o in guests" :key="o.id" class="flex min-h-10 items-center gap-3 pointer-coarse:min-h-11">
              <Checkbox :model-value="allowed.includes(o.id)" @update:model-value="allow(o.id, !!$event)" />
              <span class="min-w-0 wrap-anywhere"
                >{{ o.name
                }}<span class="block text-sm text-muted-foreground">{{
                  keysOf(o.id).length
                    ? keysOf(o.id)
                        .map(k => k.name)
                        .join(', ') + (o.scanned ? `, read ${o.scanned}` : '')
                    : 'Its key is gone from here, so it is left out of the command'
                }}</span></span
              >
            </label>
            <p v-if="elsewhere.length" class="text-sm text-muted-foreground">
              {{ elsewhere.length }} more from the other side of this site
              {{ elsewhere.length > 1 ? 'stay' : 'stays' }} allowed.
            </p>
            <p v-if="keyless.length" class="text-sm text-muted-foreground">
              Not in this list: {{ list(keyless) }}, without a known SSH key. That is fine, unless
              {{ keyless.length > 1 ? 'one of them' : 'it' }} should log in to {{ device.name }}. Then set it up as
              client first.
            </p>
          </section>
          <template v-if="pubs.length || emptied === id">
            <CopyField
              :key="command"
              :label="
                pubs.length
                  ? `Paste this ${os === 'termux' ? `in Termux on ${device.name}` : `on ${device.name}, as your normal user, without sudo`}`
                  : `This takes everyone from Quest base off ${device.name}`
              "
              :text="command"
            />
            <ul class="grid list-disc gap-1 pl-5 text-sm text-muted-foreground">
              <li>
                It replaces the list Quest base put there before, so unticked devices lose access. Keys you added
                yourself stay.
              </li>
              <li>
                Did a device get a new key after the date above? Press Scan now on its page in Gear first. That works
                for a phone too, if it scans through Termux. Otherwise change its key under SSH keys.
              </li>
              <li v-if="os === 'termux'">
                Later, open Termux and type sshd to switch it on again. Android can stop it when Termux is closed.
              </li>
              <li v-else>Keep that window open until you have logged in from a second one.</li>
            </ul>
          </template>
          <div v-else class="grid justify-items-start gap-2">
            <p>Tick who may log in, and the command appears here.</p>
            <Button type="button" variant="outline" @click="emptied = id">Take everyone off instead</Button>
          </div>
        </template>
      </template>

      <template v-else>
        <form v-if="os === 'termux' && !keysOf(id).length" class="grid gap-3" @submit.prevent="addKey">
          <CopyField :label="`First, ${device.name} needs a key. Paste this in Termux`" :text="termuxKey" />
          <Field class="gap-1.5" :data-invalid="!!refused || undefined">
            <FieldLabel for="ssh-pub">Then paste the line it shows here</FieldLabel>
            <div class="flex items-center gap-2">
              <Input
                id="ssh-pub"
                v-model="pasted"
                placeholder="ssh-ed25519 AAAA…"
                autocapitalize="none"
                autocorrect="off"
                spellcheck="false"
                autocomplete="off"
                class="flex-1"
                :aria-invalid="!!refused || undefined"
                aria-describedby="ssh-pub-h"
              /><Button
                type="submit"
                variant="secondary"
                class="h-10 min-w-24 pointer-coarse:h-11"
                :disabled="!pasted.trim()"
                >Save key</Button
              >
            </div>
            <FieldError v-if="refused" id="ssh-pub-h">{{ refused }}</FieldError>
            <FieldDescription v-else id="ssh-pub-h"
              >Only the public key. The private one stays on the phone.{{
                phoneOf(device)?.termux ? ' Or press Scan now on its page in Gear, and it comes by itself.' : ''
              }}</FieldDescription
            >
          </Field>
        </form>
        <CopyField
          v-else-if="!keysOf(id).length"
          :label="`${device.name} has no key known here. Make one there first, then scan it again`"
          text="ssh-keygen -t ed25519"
        />
        <section class="grid gap-3">
          <h3 class="font-bold">Where {{ device.name }} can log in to</h3>
          <Field v-for="o in others" :key="o.id" class="gap-1.5" :data-invalid="wrong(o.id) || undefined">
            <FieldLabel :for="'ssh-' + o.id">SSH address of {{ o.name }}</FieldLabel>
            <Input
              :id="'ssh-' + o.id"
              :model-value="address(o.id)"
              :placeholder="o.kind === 'phone' ? 'u0_a123@192.168.1.20:8022' : 'kp@192.168.1.10'"
              autocapitalize="none"
              autocorrect="off"
              spellcheck="false"
              autocomplete="off"
              :aria-invalid="wrong(o.id) || undefined"
              :aria-describedby="`ssh-${o.id}-h`"
              @update:model-value="type(o.id, String($event))"
              @change="keep(o.id)"
            />
            <FieldError v-if="wrong(o.id)" :id="`ssh-${o.id}-h`"
              >Write it as user@address, or user@address:port.</FieldError
            >
            <FieldDescription v-else :id="`ssh-${o.id}-h`">{{
              readAddress(address(o.id))
                ? `Then type: ssh ${names[o.id]}`
                : o.kind === 'phone'
                  ? 'Type whoami in Termux there for the part before the @. Leave empty to skip it.'
                  : 'Leave empty to skip it.'
            }}</FieldDescription>
          </Field>
        </section>
        <template v-if="targets.length">
          <CopyField
            :key="command"
            :label="`Paste this ${os === 'termux' ? `in Termux on ${device.name}` : `on ${device.name}, ${os === 'windows' ? 'in PowerShell' : 'as your normal user, without sudo'}`}`"
            :text="command"
          />
          <p class="text-sm text-muted-foreground">
            This only saves the short names and gives no access.{{
              notIn.length
                ? ` ${device.name} is not ticked yet for ${list(notIn)}. Choose ${notIn.length > 1 ? 'each of them' : 'it'} above, As host, and tick ${device.name} there, unless it already gets in.`
                : ''
            }}
          </p>
        </template>
        <p v-else>Fill in at least one address, and the command appears here.</p>
      </template>
    </template>
    <template #footer><Button type="button" variant="secondary" @click="closeDialog">Close</Button></template>
  </AppDialog>
</template>
