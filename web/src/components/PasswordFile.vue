<script setup lang="ts">
// Where your KeePass file is in your Nextcloud, and when it last changed. It looks at names and dates only:
// it never opens the file, and passwords are never typed or shown on this website.
import { KeyRound, SquareArrowOutUpRight } from '@lucide/vue'
import { onMounted, ref } from 'vue'
import Section from '@/components/Section.vue'
import { Button } from '@/components/ui/button'
import { api } from '@/lib/api'
import type { Cloud, Entry } from '@/lib/files'
import { byName, list } from '@/lib/files'
import { clock } from '@/lib/model'

const FOLDER = 'KeePassDB'
const files = ref<Entry[]>([])
const link = ref('')
const problem = ref('')
onMounted(async () => {
  try {
    const c: Cloud = await api({ op: 'nc' })
    // No Nextcloud or no such folder: then there is nothing to show.
    if (!c.base || !(await list('')).some(e => e.folder && e.name === FOLDER)) return
    link.value = `${c.base}/index.php/apps/files/?dir=${encodeURIComponent(`/${c.root ? `${c.root}/` : ''}${FOLDER}`)}`
    files.value = (await list(`/${FOLDER}`)).filter(e => !e.folder && /\.kdbx$/i.test(e.name)).sort(byName)
  } catch (x: any) {
    problem.value = x.message
  }
})
</script>

<template>
  <Section
    v-if="files.length || problem"
    title="Passwords"
    :description="problem ? '' : 'Open this file in your KeePass app. Quest base never opens it.'"
  >
    <p v-if="problem" class="px-2 text-sm text-muted-foreground" role="status">
      Your KeePass file could not be looked up: {{ problem }}
    </p>
    <ul v-else class="grid gap-3 px-2">
      <li v-for="f in files" :key="f.name" class="flex items-center gap-3">
        <KeyRound class="size-6 shrink-0" aria-hidden="true" />
        <div class="min-w-0">
          <p class="wrap-anywhere">{{ f.name }}</p>
          <p class="text-sm text-muted-foreground">Last changed {{ clock(f.at) }}</p>
        </div>
      </li>
    </ul>
    <template v-if="link && !problem" #action
      ><Button as="a" :href="link" target="_blank" rel="noopener noreferrer" size="sm" variant="secondary"
        >Open folder<SquareArrowOutUpRight /></Button
    ></template>
  </Section>
</template>
