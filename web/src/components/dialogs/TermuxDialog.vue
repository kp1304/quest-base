<script setup lang="ts">
// An Android phone that scans itself through Termux. It is connected from its own page in Gear, so its scans always go there.
import { useIntervalFn } from '@vueuse/core'
import { computed, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CopyField from '@/components/CopyField.vue'
import { Button } from '@/components/ui/button'
import { clock } from '@/lib/model'
import { SERVER } from '@/lib/route'
import { app, connectPhone, disconnectPhone, fail, phoneOf, scanPhone, sync } from '@/lib/store'
import { closeDialog, ui } from '@/lib/ui'

const id = ui.arg
const item = computed(() => app.items[id])
const phone = computed(() => {
  const p = phoneOf(item.value)
  return p?.termux ? p : undefined
})
const command = ref('')
const waiting = computed(() => !!phone.value && (!phone.value.seen || !!phone.value.asked))
const make = async () => {
  try {
    const c = await connectPhone(id, true)
    const cf = c.cfId && c.cfSecret
    command.value = `f=$(mktemp) && curl -fsS ${cf ? `-H 'CF-Access-Client-Id: ${c.cfId}' -H 'CF-Access-Client-Secret: ${c.cfSecret}' ` : ''}'${SERVER}/agent.php?do=file&name=quest-helper.sh' -o "$f" && bash "$f" phone connect ${c.updates ? `--updates ${c.updates} ` : ''}'${SERVER}' ${c.key}${cf ? ` ${c.cfId} ${c.cfSecret}` : ''}`
  } catch (x) {
    fail(x)
  }
}
const again = () => scanPhone(item.value).catch(fail)
const off = () =>
  disconnectPhone(item.value.host).then(() => {
    command.value = ''
  }, fail)
useIntervalFn(() => {
  if (waiting.value && !document.hidden) sync().catch(() => {})
}, 3000)
</script>

<template>
  <AppDialog
    v-if="item"
    open
    :title="`Scan ${item.name} through Termux`"
    description="Termux is a free app with a terminal for Android. A small script in it can send a scan of the phone to this page."
    @close="closeDialog"
  >
    <template v-if="command && !phone?.seen">
      <ol class="grid list-decimal gap-3 pl-5">
        <li>
          Install Termux from
          <a class="underline" href="https://f-droid.org/packages/com.termux/" target="_blank" rel="noreferrer"
            >F-Droid</a
          >, if it is not there yet.
        </li>
        <li>Open this page on {{ item.name }} itself, so you can copy there.</li>
        <li>Paste this in Termux and press enter.<CopyField class="mt-2" label="Command" :text="command" /></li>
      </ol>
      <p class="text-sm text-muted-foreground" role="status">
        Waiting for the first scan. The command is shown only now, and works for this phone alone.
      </p>
    </template>
    <template v-else>
      <p v-if="phone" class="font-bold" role="status">
        {{ phone.seen ? 'Last scan ' + clock(phone.seen) : 'Waiting for the first scan'
        }}{{ phone.seen && phone.asked ? '. A new one arrives when Termux is open' : '' }}
      </p>
      <ul class="grid list-disc gap-1 pl-5">
        <li>
          It sends the model, the Android version with the date of its security update, memory, storage and the public
          SSH keys in Termux.
        </li>
        <li>
          It does so once a day, and within a minute after <b>Scan now</b>, but only while Termux is open. Android stops
          it in the background.
        </li>
        <li>It sends nothing else, and this website cannot run anything on the phone.</li>
      </ul>
    </template>
    <template #footer>
      <Button v-if="phone?.seen" type="button" @click="again">Scan now</Button>
      <Button v-if="!command || phone?.seen" type="button" :variant="phone ? 'secondary' : 'default'" @click="make">{{
        phone ? 'Connect it again' : 'Set it up'
      }}</Button>
      <Button v-if="phone" type="button" variant="destructive" @click="off">Disconnect</Button>
      <Button type="button" variant="secondary" @click="closeDialog">Close</Button>
    </template>
  </AppDialog>
</template>
