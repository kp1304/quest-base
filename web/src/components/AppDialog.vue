<script setup lang="ts">
// The frame of every dialog: title, one line of help, content, buttons.
import {
  Dialog,
  DialogContent,
  DialogDescription,
  DialogFooter,
  DialogHeader,
  DialogTitle,
} from '@/components/ui/dialog'

withDefaults(defineProps<{ open: boolean; title: string; description?: string }>(), { description: '' })
defineEmits<{ close: [] }>()
</script>

<template>
  <Dialog :open="open" @update:open="$event || $emit('close')">
    <DialogContent
      class="max-h-[calc(100dvh-2rem)] overflow-y-auto bg-popover"
      :aria-describedby="description ? undefined : ''"
    >
      <DialogHeader class="pr-6 text-left">
        <DialogTitle class="text-xl">{{ title }}</DialogTitle>
        <DialogDescription v-if="description" class="text-pretty">{{ description }}</DialogDescription>
      </DialogHeader>
      <slot />
      <DialogFooter v-if="$slots.footer" class="flex-row flex-wrap justify-start sm:justify-start"
        ><slot name="footer"
      /></DialogFooter>
    </DialogContent>
  </Dialog>
</template>
