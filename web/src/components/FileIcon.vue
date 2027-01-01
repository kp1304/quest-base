<script setup lang="ts">
// The icon for a kind of file, or a small picture of it when there is one.
import { File, FileArchive, FileImage, FileMusic, FileText, FileVideo } from '@lucide/vue'
import { ref } from 'vue'
import { typeOf } from '@/lib/files'

defineProps<{ name: string; thumb?: string }>()
const ICONS: Record<string, any> = {
  photo: FileImage,
  video: FileVideo,
  music: FileMusic,
  document: FileText,
  archive: FileArchive,
  other: File,
}
const COLOUR: Record<string, string> = {
  photo: 'text-[var(--viz-3)]',
  video: 'text-[var(--viz-5)]',
  music: 'text-[var(--viz-7)]',
  document: 'text-[var(--viz-1)]',
  archive: 'text-[var(--viz-4)]',
  other: 'text-muted-foreground',
}
const broken = ref(false)
</script>

<template>
  <img
    v-if="thumb && !broken"
    :src="thumb"
    alt=""
    loading="lazy"
    decoding="async"
    class="size-full rounded-sm object-cover"
    @error="broken = true"
  />
  <component :is="ICONS[typeOf(name)]" v-else :class="COLOUR[typeOf(name)]" aria-hidden="true" />
</template>
