<script setup lang="ts">
import { computed, onMounted, onUnmounted, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CopyField from '@/components/CopyField.vue'
import { Button } from '@/components/ui/button'
import { Checkbox } from '@/components/ui/checkbox'
import { api } from '@/lib/api'
import { fail, waitForComputer } from '@/lib/store'
import { closeDialog } from '@/lib/ui'

const sh = ref(''), ps = ref(''), share = ref(true)
const unix = computed(() => share.value ? sh.value.replace('" install ', '" install --ssh ') : sh.value), windows = computed(() => ps.value + (share.value ? ' -Ssh' : ''))
onMounted(async () => {
  try {
    const c = await api({ op: 'pair' }), u = location.origin + location.pathname.replace(/[^/]*$/, '').replace(/\/$/, ''), cf = c.cfId && c.cfSecret
    sh.value = `f=$(mktemp) && curl -fsS ${cf ? `-H 'CF-Access-Client-Id: ${c.cfId}' -H 'CF-Access-Client-Secret: ${c.cfSecret}' ` : ''}'${u}/agent.php?do=file&name=quest-helper.sh' -o "$f" && bash "$f" install ${c.updates ? `--updates ${c.updates} ` : ''}'${u}' ${c.code}${cf ? ` ${c.cfId} ${c.cfSecret}` : ''}`
    ps.value = `$f="$env:TEMP\\quest-helper.ps1"; Invoke-WebRequest -UseBasicParsing '${u}/agent.php?do=file&name=quest-helper.ps1' ${cf ? `-Headers @{'CF-Access-Client-Id'='${c.cfId}';'CF-Access-Client-Secret'='${c.cfSecret}'} ` : ''}-OutFile $f; powershell -NoProfile -ExecutionPolicy Bypass -File $f install -Url '${u}' -Code ${c.code}${cf ? ` -CfId ${c.cfId} -CfSecret ${c.cfSecret}` : ''}${c.updates ? ` -Updates ${c.updates}` : ''}`
    waitForComputer(c.now)
  }
  catch (x: any) { closeDialog(); fail('Could not make a command: ' + x.message) }
})
onUnmounted(() => waitForComputer(0))
</script>

<template>
  <AppDialog :open="!!sh" title="Connect or update a computer" description="Run one of these on that computer, as your normal user. The command works once, for 15 minutes." @close="closeDialog">
    <label class="flex min-h-10 items-start gap-3 pointer-coarse:min-h-11">
      <Checkbox v-model="share" class="mt-1" />
      <span class="min-w-0">Share SSH keys with my other computers<span class="block text-sm text-muted-foreground">They can then connect to each other without copying keys. Leave it off for a computer you do not fully trust.</span></span>
    </label>
    <CopyField label="Linux or Mac, in a terminal" :text="unix" :rows="4" />
    <CopyField label="Windows, in PowerShell" :text="windows" :rows="4" />
    <p class="text-sm text-muted-foreground" role="status">Waiting for it to connect. This window closes by itself.</p>
    <template #footer><Button type="button" variant="secondary" @click="closeDialog">Close</Button></template>
  </AppDialog>
</template>
