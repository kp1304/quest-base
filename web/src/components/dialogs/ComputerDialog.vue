<script setup lang="ts">
import { onMounted, onUnmounted, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import CopyField from '@/components/CopyField.vue'
import { Button } from '@/components/ui/button'
import { api } from '@/lib/api'
import { fail, waitForComputer } from '@/lib/store'
import { closeDialog } from '@/lib/ui'

const sh = ref(''), ps = ref('')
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
    <CopyField label="Linux or Mac, in a terminal" :text="sh" :rows="4" />
    <CopyField label="Windows, in PowerShell" :text="ps" :rows="4" />
    <p class="text-sm text-muted-foreground" role="status">Waiting for it to connect. This window closes by itself.</p>
    <template #footer><Button type="button" variant="secondary" @click="closeDialog">Close</Button></template>
  </AppDialog>
</template>
