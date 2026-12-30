<script setup lang="ts">
import { computed, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CopyField from '@/components/CopyField.vue'
import { Button } from '@/components/ui/button'
import { api } from '@/lib/api'
import { clock } from '@/lib/model'
import { app, change, fail, say } from '@/lib/store'
import { closeDialog, ui } from '@/lib/ui'

const id = ui.arg, item = computed(() => app.items[id]), phone = computed(() => app.phones.find(p => p.host === item.value?.host))
const key = ref(''), url = location.origin + location.pathname.replace(/[^/]*$/, '') + 'agent.php?do=phone'
const make = async () => {
  try {
    const j = await api({ op: 'phone_key', host: item.value.host })
    change([[id, { ...item.value, host: j.host }]])
    app.phones = [...app.phones.filter(x => x.host !== j.host), { host: j.host, seen: 0 }]
    key.value = j.key
  }
  catch (x) { fail(x) }
}
const off = () => api({ op: 'phone_off', host: item.value.host }).then(() => { app.phones = app.phones.filter(x => x.host !== item.value.host); say('That phone can no longer send updates.') }, fail)
</script>

<template>
  <AppDialog v-if="item" open :title="`Daily updates for ${item.name}`" :description="key ? 'Do this on the iPhone, with this page open there so you can copy. The key is shown only now.' : 'A shortcut on the iPhone can send its model and iOS version here once a day. Memory and storage stay as you typed them.'" @close="closeDialog">
    <template v-if="key">
      <h3 class="font-bold">Make the shortcut</h3>
      <ol class="grid list-decimal gap-3 pl-5">
        <li>Open <b>Shortcuts</b> and press <b>+</b>.</li>
        <li>Add the action <b>Get Device Details</b>, and set it to <b>Device Model</b>.</li>
        <li>Add <b>Get Device Details</b> again, and set it to <b>System Version</b>.</li>
        <li>Add <b>Get Contents of URL</b> and paste this address.<CopyField class="mt-2" label="Address" :text="url" /></li>
        <li>Open its options. Set <b>Method</b> to <b>POST</b> and <b>Request Body</b> to <b>JSON</b>.</li>
        <li>Add three <b>Text</b> fields:
          <ul class="mt-2 grid list-disc gap-2 pl-5"><li><b>key</b>: paste this.<CopyField class="mt-2" label="Key" :text="key" /></li><li><b>model</b>: choose the Device Model result.</li><li><b>system</b>: choose the System Version result.</li></ul>
        </li>
        <li>Name it <b>Quest base</b> and press play. It should answer “Quest base has it”.</li>
      </ol>
      <h3 class="font-bold">Run it every day</h3>
      <ol class="grid list-decimal gap-3 pl-5"><li>In Shortcuts, open <b>Automation</b> and press <b>+</b>.</li><li>Choose <b>Time of Day</b>, a time, <b>Daily</b> and <b>Run Immediately</b>.</li><li>Choose the <b>Quest base</b> shortcut.</li></ol>
    </template>
    <p v-else-if="phone" class="font-bold">{{ phone.seen ? 'Last update ' + clock(phone.seen) : 'Waiting for the first update' }}</p>
    <template #footer>
      <template v-if="!key"><Button type="button" @click="make">{{ phone ? 'Make a new key' : 'Set it up' }}</Button><Button v-if="phone" type="button" variant="destructive" @click="off">Disconnect</Button></template>
      <Button type="button" variant="secondary" @click="closeDialog">Close</Button>
    </template>
  </AppDialog>
</template>
