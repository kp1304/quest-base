<script setup lang="ts">
// Computers that report app time. Turned on by a command there, never from here.
import { computed, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CopyField from '@/components/CopyField.vue'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Field, FieldLabel } from '@/components/ui/field'
import { NativeSelect } from '@/components/ui/native-select'
import { app, gear, HELPER_VERSION } from '@/lib/store'
import { closeDialog, openDialog } from '@/lib/ui'

const host = ref(app.helpers[0]?.host || ''), titles = ref(true), picked = ref<Record<string, string>>({})
const one = computed(() => app.helpers.find(h => h.host === host.value))
const system = computed({ get: () => picked.value[host.value] || (/windows/i.test(gear.value.find(g => g.host === host.value)?.spec?.os || '') ? 'windows' : 'unix'), set: v => { picked.value = { ...picked.value, [host.value]: v } } })
const command = (word: string) => system.value === 'windows' ? `powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\\QuestHelper\\quest-helper.ps1" activity-${word}` : `bash ~/.local/share/quest-helper/quest-helper.sh activity ${word}`
</script>

<template>
  <AppDialog open title="App time" description="Shows how long you used each app and window. You turn it on at each computer yourself." @close="closeDialog">
    <p v-if="!app.helpers.length">Connect a computer first.</p>
    <template v-else>
      <div class="grid items-start gap-4 min-[24rem]:grid-cols-2">
        <Field class="gap-1.5"><FieldLabel for="watch-host">Computer</FieldLabel><NativeSelect id="watch-host" v-model="host"><option v-for="h in app.helpers" :key="h.host" :value="h.host">{{ h.host }}</option></NativeSelect></Field>
        <Field class="gap-1.5"><FieldLabel for="watch-os">It runs</FieldLabel><NativeSelect id="watch-os" v-model="system"><option value="unix">Linux or Mac</option><option value="windows">Windows</option></NativeSelect></Field>
      </div>
      <p v-if="one && one.version < HELPER_VERSION">The helper on {{ one.host }} is older. It updates by itself within half an hour if you turned that on. Otherwise use Connect a computer there again.</p>
      <template v-else>
        <ol class="grid list-decimal gap-4 pl-5">
          <li>Install ActivityWatch on {{ host }} from <a href="https://activitywatch.net/downloads/" target="_blank" rel="noopener" class="underline underline-offset-4">activitywatch.net</a>, start it, and let it start with the computer. It keeps its record there.</li>
          <li class="grid gap-3">
            <label class="flex items-start gap-3"><Checkbox v-model="titles" class="mt-1" /><span class="min-w-0">Include window and browser tab names<span class="block text-sm text-muted-foreground">They show what the time was for. They can also show private things, such as a mail subject. Private browser windows are left out.</span></span></label>
            <CopyField :key="command(titles ? 'titles' : 'on')" :label="`Paste this on ${host}, as your normal user`" :text="command(titles ? 'titles' : 'on')" :rows="2" />
          </li>
        </ol>
        <CopyField :key="command('off')" label="To stop, paste this there" :text="command('off')" :rows="2" />
      </template>
    </template>
    <template #footer><Button v-if="!app.helpers.length" type="button" @click="openDialog('computer')">Connect a computer</Button><Button type="button" variant="secondary" @click="closeDialog">Close</Button></template>
  </AppDialog>
</template>
