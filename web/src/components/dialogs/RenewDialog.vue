<script setup lang="ts">
// How to renew an SSH key. It is done by the helper on the device itself: this website only shows the command.
import { computed, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CopyField from '@/components/CopyField.vue'
import { Button } from '@/components/ui/button'
import { Field, FieldLabel } from '@/components/ui/field'
import { NativeSelect } from '@/components/ui/native-select'
import { app, gear, HELPER_VERSION, hostHere } from '@/lib/store'
import { closeDialog, openDialog, ui } from '@/lib/ui'

const hosts = computed(() => app.helpers.filter(h => hostHere(h.host)))
const host = ref(
  hosts.value.find(h => h.host === gear.value.find(g => g.id === ui.arg)?.host)?.host || hosts.value[0]?.host || '',
)
const one = computed(() => hosts.value.find(h => h.host === host.value))
const windows = computed(() => /windows/i.test(gear.value.find(g => g.host === host.value)?.spec?.os || ''))
const command = (word: string) =>
  windows.value
    ? `powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\\QuestHelper\\quest-helper.ps1" ssh-${word}`
    : `bash ~/.local/share/quest-helper/quest-helper.sh ssh ${word}`
</script>

<template>
  <AppDialog
    open
    title="Renew an SSH key"
    description="A computer makes its own new key and puts it everywhere its old key opens. You start it there, so this website never touches your keys."
    @close="closeDialog"
  >
    <p v-if="!hosts.length">Connect a computer first. Its helper does the work.</p>
    <template v-else>
      <Field v-if="hosts.length > 1" class="gap-1.5"
        ><FieldLabel for="renew-host">On which computer</FieldLabel
        ><NativeSelect id="renew-host" v-model="host"
          ><option v-for="h in hosts" :key="h.host" :value="h.host">{{ h.host }}</option></NativeSelect
        ></Field
      >
      <p v-if="one && one.version < HELPER_VERSION">
        The helper on {{ host }} is older and cannot do this yet. It updates by itself within half an hour if you turned
        that on. Otherwise use Connect a computer there again.
      </p>
      <template v-else>
        <CopyField :key="command('renew')" :label="`Paste this on ${host}`" :text="command('renew')" />
        <ol class="grid list-decimal gap-2 pl-5">
          <li>It first shows which computers your key opens, and asks before it changes anything.</li>
          <li>
            The new key goes in and is tried. Only then is the old one taken out. A computer that is off gets it later,
            by itself.
          </li>
          <li>
            The old key stays on {{ host }} as a spare. GitHub and similar sites need the new key from you: it shows
            which line to add.
          </li>
          <li>
            After a few days, delete the old key:
            <CopyField :key="command('forget')" class="mt-2" label="Delete the old key" :text="command('forget')" />
          </li>
        </ol>
        <section class="grid gap-3 border-t pt-4">
          <h3 class="font-bold">Or never think about it again</h3>
          <CopyField
            :key="command('auto')"
            :label="`Renews the key on ${host} by itself once a year`"
            :text="command('auto')"
          />
          <p class="text-sm text-muted-foreground">
            It works for keys without a passphrase, and for the computers named in your SSH settings there. Connect
            devices writes those names.
          </p>
        </section>
      </template>
    </template>
    <template #footer
      ><Button v-if="!hosts.length" type="button" @click="openDialog('computer')">Connect a computer</Button
      ><Button type="button" variant="secondary" @click="closeDialog">Close</Button></template
    >
  </AppDialog>
</template>
