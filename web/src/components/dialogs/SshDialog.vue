<script setup lang="ts">
// Who may connect to a device, and where it can connect to. Ends in one command to paste there.
import { computed, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CopyField from '@/components/CopyField.vue'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Field, FieldDescription, FieldError, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { NativeSelect } from '@/components/ui/native-select'
import { aliases, canSsh, readAddress, unixCommand, windowsCommand } from '@/lib/ssh'
import { app, change, gear, isHere, keys } from '@/lib/store'
import { closeDialog, ui } from '@/lib/ui'

const devices = computed(() => gear.value.filter(g => canSsh(g) && isHere(g))), names = computed(() => aliases(gear.value))
const id = ref(devices.value.some(d => d.id === ui.arg) ? ui.arg : devices.value[0]?.id || '')
const device = computed(() => app.items[id.value]), others = computed(() => devices.value.filter(d => d.id !== id.value))
const keysOf = (g: string) => keys.value.filter(k => k.asset === g)
const system = ref<Record<string, string>>({})
const os = computed({
  get: () => system.value[id.value] || (/windows/i.test(device.value?.spec?.os || '') ? 'windows' : 'unix'),
  set: v => { system.value = { ...system.value, [id.value]: v } },
})
const allowed = computed((): string[] => device.value?.sshFrom || [])
const allow = (g: string, on: boolean) => change([[id.value, { ...device.value, sshFrom: on ? [...allowed.value, g] : allowed.value.filter(x => x !== g) }]])
const typed = ref<Record<string, string>>({})
const address = (g: string) => typed.value[g] ?? app.items[g]?.ssh ?? ''
const type = (g: string, s: string) => { typed.value[g] = s }
const keep = (g: string) => { const s = address(g).trim(); if ((!s || readAddress(s)) && s !== (app.items[g].ssh || '')) change([[g, { ...app.items[g], ssh: s }]]) }
const wrong = (g: string) => !!address(g).trim() && !readAddress(address(g))
const targets = computed(() => others.value.filter(o => readAddress(address(o.id))).map(o => ({ alias: names.value[o.id], address: address(o.id) })))
const command = computed(() => {
  const plan = { keys: others.value.filter(o => allowed.value.includes(o.id)).flatMap(o => keysOf(o.id).map(k => k.pub)), targets: targets.value }
  return os.value === 'windows' ? windowsCommand(plan) : unixCommand(plan)
})
</script>

<template>
  <AppDialog open title="Connect devices by SSH" description="Do this once per device. You paste the command there yourself, so this website never gets into your devices." @close="closeDialog">
    <p v-if="devices.length < 2">Add at least two computers or servers to Gear first.</p>
    <template v-else>
      <div class="grid items-start gap-4 min-[24rem]:grid-cols-2">
        <Field class="gap-1.5"><FieldLabel for="ssh-device">Set up this device</FieldLabel><NativeSelect id="ssh-device" v-model="id"><option v-for="d in devices" :key="d.id" :value="d.id">{{ d.name }}</option></NativeSelect></Field>
        <Field class="gap-1.5"><FieldLabel for="ssh-os">It runs</FieldLabel><NativeSelect id="ssh-os" v-model="os"><option value="unix">Linux or Mac</option><option value="windows">Windows</option></NativeSelect></Field>
      </div>

      <section class="grid gap-2">
        <h3 class="font-bold">Who may connect to it</h3>
        <p v-if="os === 'windows'" class="text-sm text-muted-foreground">Connecting into Windows needs an SSH server there, so this only sets up connecting from it.</p>
        <template v-else>
          <label v-for="o in others" :key="o.id" class="flex min-h-10 items-center gap-3 pointer-coarse:min-h-11">
            <Checkbox :model-value="allowed.includes(o.id)" :disabled="!keysOf(o.id).length && !allowed.includes(o.id)" @update:model-value="allow(o.id, !!$event)" />
            <span class="min-w-0 wrap-anywhere">{{ o.name }}<span class="block text-sm text-muted-foreground">{{ keysOf(o.id).map(k => k.name).join(', ') || 'No SSH key known yet' }}</span></span>
          </label>
        </template>
      </section>

      <section class="grid gap-3">
        <h3 class="font-bold">Where it can connect to</h3>
        <Field v-for="o in others" :key="o.id" class="gap-1.5" :data-invalid="wrong(o.id) || undefined">
          <FieldLabel :for="'ssh-' + o.id">SSH address of {{ o.name }}</FieldLabel>
          <Input :id="'ssh-' + o.id" :model-value="address(o.id)" placeholder="kp@192.168.1.10" autocapitalize="none" autocorrect="off" spellcheck="false" autocomplete="off" :aria-invalid="wrong(o.id) || undefined" :aria-describedby="`ssh-${o.id}-h`" @update:model-value="type(o.id, String($event))" @change="keep(o.id)" />
          <FieldError v-if="wrong(o.id)" :id="`ssh-${o.id}-h`">Write it as user@address, or user@address:port.</FieldError>
          <FieldDescription v-else :id="`ssh-${o.id}-h`">{{ readAddress(address(o.id)) ? `Then type: ssh ${names[o.id]}` : 'Leave empty to skip it.' }}</FieldDescription>
        </Field>
      </section>

      <CopyField v-if="!keysOf(id).length" :label="`${device.name} has no key known here. Make one there first, then scan it again`" text="ssh-keygen -t ed25519" />
      <CopyField :key="command" :label="`Paste this on ${device.name}, as your normal user`" :text="command" />
      <p v-if="os === 'unix'" class="text-sm text-muted-foreground">Your own keys and settings there stay. Run it again after a change: it replaces only the list from Quest base, so unticked devices lose access.</p>
    </template>
    <template #footer><Button type="button" variant="secondary" @click="closeDialog">Close</Button></template>
  </AppDialog>
</template>
