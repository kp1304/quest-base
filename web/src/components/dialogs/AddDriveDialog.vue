<script setup lang="ts">
// How to put a drive on the list. A command at the computer it is in, never from here.
import { Cloud } from '@lucide/vue'
import { computed, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CopyField from '@/components/CopyField.vue'
import { Button } from '@/components/ui/button'
import { Field, FieldLabel } from '@/components/ui/field'
import { Input } from '@/components/ui/input'
import { NativeSelect } from '@/components/ui/native-select'
import { app, gear, HELPER_VERSION } from '@/lib/store'
import { closeDialog, openDialog } from '@/lib/ui'

defineProps<{ cloud: boolean }>()
const emit = defineEmits<{ nextcloud: [] }>()
const host = ref(app.helpers[0]?.host || ''), folder = ref(''), name = ref(''), picked = ref<Record<string, string>>({})
const one = computed(() => app.helpers.find(h => h.host === host.value))
const system = computed({ get: () => picked.value[host.value] || (/windows/i.test(gear.value.find(g => g.host === host.value)?.spec?.os || '') ? 'windows' : 'unix'), set: v => { picked.value = { ...picked.value, [host.value]: v } } })
const example = computed(() => system.value === 'windows' ? 'E:\\' : '/media/kp/USB')
const text = computed(() => {
  const f = folder.value.trim() || example.value, n = name.value.trim(), w = system.value === 'windows', q = (s: string) => w ? `'${s.replace(/'/g, '\'\'')}'` : `'${s.replace(/'/g, `'\\''`)}'`
  // A closing \\ before a quote would swallow the quote, so E:\\ is written as E:\\. there.
  return w ? `powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\\QuestHelper\\quest-helper.ps1" files-add ${q(f.replace(/\\$/, '\\.'))}${n ? ' ' + q(n) : ''}` : `bash ~/.local/share/quest-helper/quest-helper.sh files add ${q(f)}${n ? ' ' + q(n) : ''}`
})
</script>

<template>
  <AppDialog open title="Add a drive" description="Plug it in, then run one command on that computer. Only names, sizes and dates are sent, never what is in the files." @close="closeDialog">
    <p v-if="!app.helpers.length">Connect a computer first. It does the listing.</p>
    <template v-else>
      <div class="grid items-start gap-4 min-[24rem]:grid-cols-2">
        <Field class="gap-1.5"><FieldLabel for="drive-host">Computer it is in</FieldLabel><NativeSelect id="drive-host" v-model="host"><option v-for="h in app.helpers" :key="h.host" :value="h.host">{{ h.host }}</option></NativeSelect></Field>
        <Field class="gap-1.5"><FieldLabel for="drive-os">It runs</FieldLabel><NativeSelect id="drive-os" v-model="system"><option value="unix">Linux or Mac</option><option value="windows">Windows</option></NativeSelect></Field>
      </div>
      <p v-if="one && one.version < HELPER_VERSION">The helper on {{ one.host }} is older. It updates by itself within half an hour if you turned that on. Otherwise use Connect a computer there again.</p>
      <template v-else>
        <Field class="gap-1.5"><FieldLabel for="drive-folder">Folder or drive</FieldLabel><Input id="drive-folder" v-model="folder" :placeholder="example" autocapitalize="none" autocorrect="off" spellcheck="false" /></Field>
        <Field class="gap-1.5"><FieldLabel for="drive-name">What you call it</FieldLabel><Input id="drive-name" v-model="name" placeholder="Blue flash drive" /></Field>
        <CopyField :label="system === 'windows' ? `Paste this into PowerShell on ${host}` : `Paste this into a terminal on ${host}, as your normal user`" :text="text" />
        <p class="text-sm text-muted-foreground">While that drive is connected, its list is renewed once a day. In another computer with the helper, it is recognised as the same drive. Hidden files and system folders are left out.</p>
        <p v-if="system === 'unix'" class="text-sm text-muted-foreground">Google Drive and other clouds: set them up in rclone there, then fill in the name of the remote as the folder, such as <code>gdrive:</code></p>
      </template>
    </template>
    <section v-if="cloud" class="grid justify-items-start gap-3 border-t pt-4"><h3 class="font-bold">Your Nextcloud</h3><p class="text-sm text-muted-foreground">It is connected already, so this page can read its list itself.</p><Button type="button" variant="secondary" @click="emit('nextcloud')"><Cloud />List my Nextcloud</Button></section>
    <template #footer><Button v-if="!app.helpers.length" type="button" @click="openDialog('computer')">Connect a computer</Button><Button type="button" variant="secondary" @click="closeDialog">Close</Button></template>
  </AppDialog>
</template>
