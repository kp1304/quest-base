<script setup lang="ts">
// Listing drives. Turned on once at each computer, never from here.
import { Cloud } from '@lucide/vue'
import { computed, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CopyField from '@/components/CopyField.vue'
import { Button } from '@/components/ui/button'
import { Field, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { NativeSelect } from '@/components/ui/native-select'
import { app, gear, HELPER_VERSION, hostHere } from '@/lib/store'
import { closeDialog, openDialog } from '@/lib/ui'

const props = defineProps<{ cloud: boolean; auto: string[] }>()
const emit = defineEmits<{ nextcloud: [] }>()
const helpers = computed(() => app.helpers.filter(h => hostHere(h.host)))
const host = ref((helpers.value.find(h => !props.auto.includes(h.host)) || helpers.value[0])?.host || '')
const folder = ref('')
const name = ref('')
const picked = ref<Record<string, string>>({})
const one = computed(() => app.helpers.find(h => h.host === host.value))
const system = computed({
  get: () =>
    picked.value[host.value] ||
    (/windows/i.test(gear.value.find(g => g.host === host.value)?.spec?.os || '') ? 'windows' : 'unix'),
  set: v => {
    picked.value = { ...picked.value, [host.value]: v }
  },
})
const example = computed(() => (system.value === 'windows' ? 'E:\\' : '/media/kp/USB'))
const text = computed(() => {
  const f = folder.value.trim() || example.value
  const n = name.value.trim()
  const w = system.value === 'windows'
  const q = (s: string) => (w ? `'${s.replace(/'/g, "''")}'` : `'${s.replace(/'/g, `'\\''`)}'`)
  // A closing \\ before a quote would swallow the quote, so E:\\ is written as E:\\. there.
  return w
    ? `powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\\QuestHelper\\quest-helper.ps1" files-add ${q(f.replace(/\\$/, '\\.'))}${n ? ' ' + q(n) : ''}`
    : `bash ~/.local/share/quest-helper/quest-helper.sh files add ${q(f)}${n ? ' ' + q(n) : ''}`
})
const helper = (w: string) =>
  system.value === 'windows'
    ? `powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\\QuestHelper\\quest-helper.ps1" ${w}`
    : `bash ~/.local/share/quest-helper/quest-helper.sh ${w}`
const where = computed(() =>
  system.value === 'windows'
    ? `Paste this into PowerShell on ${host.value}`
    : `Paste this into a terminal on ${host.value}, as your normal user`,
)
</script>

<template>
  <AppDialog
    open
    title="List your drives"
    description="Turn it on once on each computer. After that, every drive you plug in there is listed by itself."
    @close="closeDialog"
  >
    <p v-if="!helpers.length">Connect a computer first. It does the listing.</p>
    <template v-else>
      <div class="grid items-start gap-4 min-[24rem]:grid-cols-2">
        <Field class="gap-1.5"
          ><FieldLabel for="drive-host">Computer</FieldLabel
          ><NativeSelect id="drive-host" v-model="host"
            ><option v-for="h in helpers" :key="h.host" :value="h.host">
              {{ h.host }}{{ auto.includes(h.host) ? ' (on)' : '' }}
            </option></NativeSelect
          ></Field
        >
        <Field class="gap-1.5"
          ><FieldLabel for="drive-os">It runs</FieldLabel
          ><NativeSelect id="drive-os" v-model="system"
            ><option value="unix">Linux or Mac</option>
            <option value="windows">Windows</option></NativeSelect
          ></Field
        >
      </div>
      <p v-if="one && one.version < HELPER_VERSION">
        The helper on {{ one.host }} is older. It updates by itself within half an hour if you turned that on. Otherwise
        use Connect a computer there again.
      </p>
      <template v-else>
        <template v-if="auto.includes(host)"
          ><p>{{ host }} lists its drives by itself. Just plug one in.</p>
          <CopyField
            :key="host + 'off'"
            label="To stop, paste this there"
            :text="helper(system === 'windows' ? 'files-auto-off' : 'files auto off')"
        /></template>
        <CopyField
          v-else
          :key="host + 'on'"
          :label="where"
          :text="helper(system === 'windows' ? 'files-auto' : 'files auto')"
        />
        <ul class="grid list-disc gap-1.5 pl-5 text-sm text-muted-foreground">
          <li>It lists your own folder on that computer, and every other disk, flash drive and network drive.</li>
          <li>
            Your files stay where they are. Only names, sizes, dates and the health of the disk are sent, never what is
            in a file.
          </li>
          <li>
            Somebody else's flash drive gets listed too. Press the pencil on it and Remove, and it does not come back.
          </li>
        </ul>
        <details class="border-t pt-4">
          <summary class="cursor-pointer font-bold">Only one folder, or a cloud such as Google Drive</summary>
          <div class="mt-3 grid gap-4">
            <Field class="gap-1.5"
              ><FieldLabel for="drive-folder">Folder or drive</FieldLabel
              ><Input
                id="drive-folder"
                v-model="folder"
                :placeholder="example"
                autocapitalize="none"
                autocorrect="off"
                spellcheck="false"
            /></Field>
            <Field class="gap-1.5"
              ><FieldLabel for="drive-name">What you call it</FieldLabel
              ><Input id="drive-name" v-model="name" placeholder="Blue flash drive"
            /></Field>
            <CopyField :label="where" :text="text" />
            <p v-if="system === 'unix'" class="text-sm text-muted-foreground">
              Clouds: set them up in rclone there, then fill in the name of the remote as the folder, such as
              <code>gdrive:</code>
            </p>
          </div>
        </details>
      </template>
    </template>
    <section v-if="cloud" class="grid justify-items-start gap-3 border-t pt-4">
      <h3 class="font-bold">Your Nextcloud</h3>
      <p class="text-sm text-muted-foreground">It is connected already, so this page can read its list itself.</p>
      <Button type="button" variant="secondary" @click="emit('nextcloud')"><Cloud />List my Nextcloud</Button>
    </section>
    <template #footer
      ><Button v-if="!helpers.length" type="button" @click="openDialog('computer')">Connect a computer</Button
      ><Button type="button" variant="secondary" @click="closeDialog">Close</Button></template
    >
  </AppDialog>
</template>
