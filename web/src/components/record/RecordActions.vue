<script setup lang="ts">
// The buttons under an item you look at. Which ones there are depends on what it is.
import { Check, Copy, Link, MapPin, Pencil, RefreshCw, RotateCcw, Smartphone } from '@lucide/vue'
import { computed } from 'vue'
import { Button } from '@/components/ui/button'
import { api } from '@/lib/api'
import { isDone, isTermed } from '@/lib/model'
import { openItem } from '@/lib/route'
import { canSsh, sshCommand } from '@/lib/ssh'
import type { Helper } from '@/lib/store'
import { app, checkKey, copy, fail, HELPER_VERSION, phoneOf, renew, say, scanPhone, toggleDone } from '@/lib/store'
import { openDialog } from '@/lib/ui'

const props = defineProps<{ id: string; item: any; helper?: Helper }>()
const finishable = computed(() => ['quest', 'upkeep'].includes(props.item.t))
const finished = computed(() => isDone(props.item) || !!props.item.closed)
const termux = computed(() => props.item.t === 'asset' && !!phoneOf(props.item)?.termux)
const rescan = () =>
  api({ op: 'scan', host: props.helper!.host }).then(
    () => say(`Asked ${props.helper!.host} for a new scan. It arrives here when ready.`),
    fail,
  )
</script>

<template>
  <Button type="button" @click="openItem(id, 'edit')"><Pencil />Edit</Button>
  <Button v-if="finishable" type="button" variant="secondary" @click="toggleDone(id)"
    ><component :is="finished ? RotateCcw : Check" />{{
      finished ? 'Reopen' : item.t === 'quest' ? 'Complete' : 'Mark done'
    }}</Button
  >
  <Button
    v-if="item.t === 'asset' && isTermed(item) && item.every && ['manual', ''].includes(item.term)"
    type="button"
    variant="secondary"
    @click="renew(id)"
    ><RefreshCw />Renewed</Button
  >
  <template v-if="item.t === 'key'">
    <Button v-if="item.every" type="button" variant="secondary" @click="checkKey(id)"
      ><RefreshCw />Checked today</Button
    >
    <Button type="button" variant="secondary" @click="copy(item.pub, 'Copied the public key.')"
      ><Copy />Copy key</Button
    >
    <Button
      type="button"
      variant="secondary"
      @click="
        copy(
          `mkdir -p ~/.ssh && chmod 700 ~/.ssh && echo '${item.pub}' >> ~/.ssh/authorized_keys && chmod 600 ~/.ssh/authorized_keys`,
          'Copied. Paste it into a terminal on the server.',
        )
      "
      ><Copy />Copy command for a server</Button
    >
  </template>
  <template v-if="item.t === 'asset' && canSsh(item)">
    <Button
      v-if="item.ssh"
      type="button"
      variant="secondary"
      @click="copy(sshCommand(item.ssh), 'Copied. Paste it into a terminal.')"
      ><Copy />Copy SSH command</Button
    >
    <Button type="button" variant="secondary" @click="openDialog('ssh', id)"><Link />SSH setup</Button>
  </template>
  <Button v-if="helper && helper.version >= HELPER_VERSION" type="button" variant="secondary" @click="rescan"
    ><RefreshCw />Scan now</Button
  >
  <Button v-else-if="helper" type="button" variant="secondary" @click="openDialog('computer')">Update helper</Button>
  <Button
    v-if="app.mode === 'server' && item.kind === 'phone'"
    type="button"
    variant="secondary"
    @click="openDialog('track')"
    ><MapPin />Location</Button
  >
  <Button v-if="termux && phoneOf(item)?.seen" type="button" variant="secondary" @click="scanPhone(item).catch(fail)"
    ><RefreshCw />Scan now</Button
  >
  <Button
    v-if="app.mode === 'server' && item.kind === 'phone' && canSsh(item)"
    type="button"
    variant="secondary"
    @click="openDialog('termux', id)"
    ><Smartphone />{{ termux ? 'Termux' : 'Scan through Termux' }}</Button
  >
  <Button
    v-if="app.mode === 'server' && item.kind === 'phone' && !termux && !/android/i.test(item.spec?.os || '')"
    type="button"
    variant="secondary"
    @click="openDialog('daily', id)"
    ><Smartphone />Daily iPhone updates</Button
  >
</template>
