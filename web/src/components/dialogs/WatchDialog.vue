<script setup lang="ts">
// Computers that report app time. Turned on by a command there, never from here.
import { computed, onMounted, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CopyField from '@/components/CopyField.vue'
import type { Worker } from '@/components/ModelSelect.vue'
import ModelSelect from '@/components/ModelSelect.vue'
import StoreLink from '@/components/StoreLink.vue'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { Field, FieldLabel } from '@/components/ui/field'
import { NativeSelect } from '@/components/ui/native-select'
import { api } from '@/lib/api'
import type { Sorter } from '@/lib/day'
import { bounds } from '@/lib/day'
import { today } from '@/lib/model'
import { app, fail, gear, HELPER_VERSION, hostHere, say } from '@/lib/store'
import { closeDialog, openDialog } from '@/lib/ui'

const helpers = computed(() => app.helpers.filter(h => hostHere(h.host)))
const host = ref(app.helpers.find(h => hostHere(h.host))?.host || '')
const titles = ref(true)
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
const command = (word: string) =>
  system.value === 'windows'
    ? `powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\\QuestHelper\\quest-helper.ps1" activity-${word}`
    : `bash ~/.local/share/quest-helper/quest-helper.sh activity ${word}`

/* sorting window names with your own AI */
const videos = ref(0)
const sorter = ref<Sorter>()
onMounted(() =>
  api({ op: 'day', day: today(), ...bounds(today()) }).then(j => {
    sorter.value = j.sorter
    videos.value = j.videos
  }, fail),
)
const choose = async (w: Worker, again = false) => {
  try {
    sorter.value = await api({ op: 'sorter', ...w, again })
    if (again) say('It starts over the next time that computer is idle.')
  } catch (x) {
    fail(x)
  }
}
</script>

<template>
  <AppDialog
    open
    title="App time"
    description="Shows how long you used each app and window. You turn it on at each computer yourself."
    @close="closeDialog"
  >
    <p v-if="!helpers.length">Connect a computer first.</p>
    <template v-else>
      <div class="grid items-start gap-4 min-[24rem]:grid-cols-2">
        <Field class="gap-1.5"
          ><FieldLabel for="watch-host">Computer</FieldLabel
          ><NativeSelect id="watch-host" v-model="host"
            ><option v-for="h in helpers" :key="h.host" :value="h.host">{{ h.host }}</option></NativeSelect
          ></Field
        >
        <Field class="gap-1.5"
          ><FieldLabel for="watch-os">It runs</FieldLabel
          ><NativeSelect id="watch-os" v-model="system"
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
        <ol class="grid list-decimal gap-4 pl-5">
          <li>
            Install ActivityWatch on {{ host }}, start it, and let it start with the computer. It keeps its record
            there.
            <div class="mt-2 flex flex-wrap gap-3">
              <StoreLink
                href="https://activitywatch.net/downloads/"
                icon="download"
                note="Download"
                store="ActivityWatch"
              />
            </div>
          </li>
          <li class="grid gap-3">
            <label class="flex items-start gap-3"
              ><Checkbox v-model="titles" class="mt-1" /><span class="min-w-0"
                >Include window and browser tab names<span class="block text-sm text-muted-foreground"
                  >They show what the time was for. They can also show private things, such as a mail subject. Private
                  browser windows are left out.</span
                ></span
              ></label
            >
            <CopyField
              :key="command(titles ? 'titles' : 'on')"
              :label="`Paste this on ${host}, as your normal user`"
              :text="command(titles ? 'titles' : 'on')"
            />
          </li>
          <li v-if="titles">
            For YouTube channel names, add its extension to each browser you use on {{ host }}. Open this page in that
            browser first.
            <div class="mt-2 flex flex-wrap gap-3">
              <StoreLink
                href="https://chromewebstore.google.com/detail/activitywatch-web-watcher/nglaklhklhcoonedhgnpgddginnjdadi"
                icon="browser"
                note="Brave, Chrome or Edge"
                store="Chrome Web Store"
              /><StoreLink
                href="https://addons.mozilla.org/firefox/addon/aw-watcher-web/"
                icon="browser"
                note="Firefox"
                store="Firefox Add-ons"
              />
            </div>
            <p class="mt-2 text-sm text-muted-foreground">
              Only YouTube addresses leave that computer, and YouTube is asked once who made each video.<template
                v-if="videos"
              >
                {{ videos }} videos known so far.</template
              >
            </p>
          </li>
        </ol>
        <CopyField :key="command('off')" label="To stop, paste this there" :text="command('off')" />
      </template>
      <section v-if="sorter" class="grid gap-3 border-t pt-4">
        <h3 class="font-bold">Let your own AI explain the names</h3>
        <p class="text-sm text-muted-foreground">
          It adds the site, a few words on what it was about, and a group. Names go to that computer only. It works in
          small batches while nobody has used that computer for 5 minutes and no Steam game is open, and each batch is
          forgotten afterwards.
        </p>
        <ModelSelect id="sorter" :chosen="sorter" @choose="choose($event)" />
        <div v-if="sorter.model" class="flex flex-wrap items-center gap-x-4 gap-y-2 text-sm">
          <span role="status">{{ sorter.done }} names explained, {{ sorter.waiting }} waiting.</span
          ><Button
            v-if="sorter.done"
            type="button"
            size="sm"
            variant="ghost"
            @click="choose({ host: sorter.host, model: sorter.model }, true)"
            >Start over</Button
          >
        </div>
      </section>
    </template>
    <template #footer
      ><Button v-if="!helpers.length" type="button" @click="openDialog('computer')">Connect a computer</Button
      ><Button type="button" variant="secondary" @click="closeDialog">Close</Button></template
    >
  </AppDialog>
</template>
