<script setup lang="ts">
// Choosing another folder in Nextcloud for a file or folder.
import { CornerLeftUp, Folder } from '@lucide/vue'
import { computed, onMounted, ref } from 'vue'
import AppDialog from '@/components/AppDialog.vue'
import { Button } from '@/components/ui/button'
import { byName, join, list } from '@/lib/files'

const props = defineProps<{ name: string; from: string }>()
const emit = defineEmits<{ close: []; move: [to: string] }>()
const dir = ref(props.from)
const folders = ref<string[]>()
const problem = ref('')
let asked = 0
const open = async (path: string) => {
  const mine = ++asked
  dir.value = path
  folders.value = undefined
  problem.value = ''
  try {
    const l = await list(path)
    if (mine === asked)
      folders.value = l
        .filter(e => e.folder && !e.name.startsWith('.') && join(path, e.name) !== join(props.from, props.name))
        .sort(byName)
        .map(e => e.name)
  } catch (x: any) {
    if (mine === asked) {
      folders.value = []
      problem.value = x.message
    }
  }
}
onMounted(() => open(props.from))
const here = computed(() => dir.value.split('/').filter(Boolean).at(-1) || 'My files')
</script>

<template>
  <AppDialog open :title="`Move ${name}`" description="Open the folder it should go to." @close="emit('close')">
    <p class="font-bold wrap-anywhere">{{ here }}</p>
    <div class="grid max-h-[45dvh] content-start gap-1 overflow-y-auto">
      <Button
        v-if="dir"
        type="button"
        variant="ghost"
        class="justify-start"
        @click="open(dir.slice(0, dir.lastIndexOf('/')))"
        ><CornerLeftUp />One folder up</Button
      >
      <Button
        v-for="f in folders"
        :key="f"
        type="button"
        variant="ghost"
        class="h-auto min-h-10 justify-start text-left whitespace-normal wrap-anywhere"
        @click="open(join(dir, f))"
        ><Folder class="fill-current text-shelf" />{{ f }}</Button
      >
      <p v-if="problem" class="px-3 text-destructive" role="alert">{{ problem }}</p>
      <p v-else-if="!folders" class="px-3 text-muted-foreground" role="status">Opening the folder</p>
      <p v-else-if="!folders.length" class="px-3 text-muted-foreground">No folders in here.</p>
    </div>
    <template #footer
      ><Button type="button" :disabled="dir === from || !folders" @click="emit('move', dir)">Move here</Button
      ><Button type="button" variant="secondary" @click="emit('close')">Cancel</Button></template
    >
  </AppDialog>
</template>
