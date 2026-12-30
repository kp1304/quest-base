<script setup lang="ts">
// Which computers share their SSH keys, and the one command each still needs.
import { computed, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CopyField from '@/components/CopyField.vue'
import { Badge } from '@/components/ui/badge'
import { Button } from '@/components/ui/button'
import { Field, FieldLabel } from '@/components/ui/field'
import { Item, ItemContent, ItemDescription, ItemTitle } from '@/components/ui/item'
import { NativeSelect } from '@/components/ui/native-select'
import type { System } from '@/lib/ssh'
import { serverCommand, shareCommand, systemOf } from '@/lib/ssh'
import type { Helper } from '@/lib/store'
import { app, gear, HELPER_VERSION } from '@/lib/store'
import { closeDialog, openDialog, ui } from '@/lib/ui'

const gearOf = (h: Helper) => gear.value.find(g => g.host === h.host)
const reachable = (h: Helper) => !!h.ssh && (h.ssh.open || !!gearOf(h)?.ssh)
const about = (h: Helper) => !h.ssh ? 'Its key is not shared.' : reachable(h) ? `From the others, type: ssh ${h.host}` : 'It can connect to the others. They cannot connect to it yet.'
const host = ref(app.helpers.some(h => h.host === ui.arg) ? ui.arg : (app.helpers.find(h => !h.ssh) || app.helpers.find(h => !reachable(h)) || app.helpers[0])?.host || '')
const one = computed(() => app.helpers.find(h => h.host === host.value))
const picked = ref<Record<string, System>>({})
const system = computed<System>({ get: () => picked.value[host.value] || systemOf(one.value && gearOf(one.value)?.spec?.os), set: v => { picked.value = { ...picked.value, [host.value]: v } } })
</script>

<template>
  <AppDialog open title="Connect devices by SSH" description="Computers that share their key accept each other by themselves, also after a reinstall." @close="closeDialog">
    <p v-if="!app.helpers.length">Connect a computer first. Do the same on each one you want to reach.</p>
    <template v-else>
      <div class="grid gap-2">
        <Item v-for="h in app.helpers" :key="h.host" variant="outline" size="sm">
          <ItemContent>
            <ItemTitle class="flex-wrap text-base">{{ h.host }}<Badge :variant="h.ssh ? 'success' : 'warning'">{{ h.ssh ? 'Sharing' : 'Not sharing' }}</Badge></ItemTitle>
            <ItemDescription>{{ about(h) }}</ItemDescription>
          </ItemContent>
        </Item>
      </div>

      <section v-if="one" class="grid gap-4">
        <div class="grid items-start gap-4 min-[24rem]:grid-cols-2">
          <Field class="gap-1.5"><FieldLabel for="ssh-device">Set up</FieldLabel><NativeSelect id="ssh-device" v-model="host"><option v-for="h in app.helpers" :key="h.host" :value="h.host">{{ h.host }}</option></NativeSelect></Field>
          <Field class="gap-1.5"><FieldLabel for="ssh-os">It runs</FieldLabel><NativeSelect id="ssh-os" v-model="system"><option value="linux">Linux</option><option value="mac">Mac</option><option value="windows">Windows</option></NativeSelect></Field>
        </div>
        <p v-if="one.version < HELPER_VERSION">The helper on {{ one.host }} is older. It updates by itself within half an hour if you turned that on. Otherwise press Connect a computer and run the new command there.</p>
        <template v-else>
          <CopyField v-if="!one.ssh" :key="'on' + shareCommand(system)" :label="`Share its key. Paste this on ${one.host}, as your normal user`" :text="shareCommand(system)" :rows="2" />
          <template v-if="!reachable(one)">
            <CopyField v-if="serverCommand(system)" :key="'server' + system" :label="`Only if the others should connect to ${one.host}. ${system === 'windows' ? 'Paste this in PowerShell (Admin)' : 'Paste this there'}`" :text="serverCommand(system)" :rows="2" />
            <p v-else class="text-sm">Only if the others should connect to it: on that Mac, open System Settings, General, Sharing, and turn on Remote Login.</p>
          </template>
          <CopyField v-if="one.ssh" :key="'off' + shareCommand(system)" label="To stop sharing, paste this there" :text="shareCommand(system, false)" :rows="2" />
        </template>
      </section>
      <p class="text-sm text-muted-foreground">Phones are left out, because they have no SSH. Shared keys work from your own networks only: home, ZeroTier and similar. Keys you added yourself stay as they are. Lost a computer? Press Disconnect in Homelab, and the others stop accepting it.</p>
    </template>
    <template #footer>
      <Button type="button" @click="openDialog('computer')">Connect a computer</Button>
      <Button type="button" variant="secondary" @click="closeDialog">Close</Button>
    </template>
  </AppDialog>
</template>
